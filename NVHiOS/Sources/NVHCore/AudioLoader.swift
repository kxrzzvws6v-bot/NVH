import Foundation
import AVFoundation

/// 音视频导入与解码，替代 Kotlin 的 MediaExtractor + MediaCodec。
/// 输出连续 [Float] PCM（单声道，去 DC），与原始安卓实现一致：
/// 原实现按 16bit PCM 读取、多声道取平均、再 removeDC。
public enum AudioLoader {

    public struct DecodedAudio {
        public let pcm: [Float]
        public let sampleRate: Int
        public let durationSec: Float
        public init(pcm: [Float], sampleRate: Int, durationSec: Float) {
            self.pcm = pcm
            self.sampleRate = sampleRate
            self.durationSec = durationSec
        }
    }

    public enum LoadError: Error, LocalizedError {
        case noAudioTrack
        case badSampleRate
        case noPCM
        public var errorDescription: String? {
            switch self {
            case .noAudioTrack: return "文件中没有音轨"
            case .badSampleRate: return "无法读取采样率"
            case .noPCM: return "音频解码结果为空"
            }
        }
    }

    /// 从视频 URL 解码音轨。url 必须是 security-scoped 且已 startAccessing。
    /// 解码在调用线程执行，调用方负责放到后台队列。
    public static func decode(url: URL) throws -> DecodedAudio {
        let asset = AVURLAsset(url: url)
        let tracks = try asset.tracks(withMediaType: .audio)
        guard let track = tracks.first else { throw LoadError.noAudioTrack }

        // 以 16bit 小端 PCM 读取，复刻 MediaCodec 的 ENCODING_PCM_16BIT 行为
        let outputSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: outputSettings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw LoadError.noAudioTrack }
        reader.add(output)

        guard let describedFmt = track.formatDescriptions.first else { throw LoadError.badSampleRate }
        let cmDesc = describedFmt as! CMAudioFormatDescription
        // iOS SDK 中该初始化器返回非 Optional（macOS SDK 为 Optional），故不能用 guard let
        let avFormat = AVAudioFormat(cmAudioFormatDescription: cmDesc)
        let fs = Int(avFormat.sampleRate)
        guard fs > 0 else { throw LoadError.badSampleRate }
        let channels = max(1, Int(avFormat.channelCount))

        guard reader.startReading() else { throw LoadError.noPCM }

        // 用 [Int16] 暂存，避免 Swift Array<Float> 反复扩容的装箱开销
        var ints = [Int16]()
        ints.reserveCapacity(fs * 60)
        while reader.status == .reading {
            guard let buffer = output.copyNextSampleBuffer() else { break }
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            var length = 0
            var rawPtr: UnsafeMutablePointer<CChar>? = nil
            let st = CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: &length,
                                                 totalLengthOut: nil, dataPointerOut: &rawPtr)
            guard st == noErr, let raw = rawPtr else { continue }
            let sampleCount = length / MemoryLayout<Int16>.size
            raw.withMemoryRebound(to: Int16.self, capacity: sampleCount) { int16Ptr in
                let buf = UnsafeBufferPointer(start: int16Ptr, count: sampleCount)
                ints.append(contentsOf: buf)
            }
            CMSampleBufferInvalidate(buffer)
        }
        if reader.status == .failed { throw LoadError.noPCM }

        guard !ints.isEmpty else { throw LoadError.noPCM }

        // 多声道取平均并归一化到 [-1,1)，与原实现 sum/ch/32768 一致
        let frames = ints.count / channels
        var floatPCM = [Float]()
        floatPCM.reserveCapacity(frames)
        for i in 0..<frames {
            var sum: Float = 0
            let base = i * channels
            for c in 0..<channels {
                sum += Float(ints[base + c]) / 32768.0
            }
            floatPCM.append(sum / Float(channels))
        }

        let pcm = NVHEngine.removeDC(floatPCM)
        let duration = Float(frames) / Float(fs)
        return DecodedAudio(pcm: pcm, sampleRate: fs, durationSec: duration)
    }
}
