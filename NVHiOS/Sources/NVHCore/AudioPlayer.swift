import Foundation
import AVFoundation
import Combine

/// 音频播放，替代 Kotlin 的 MediaPlayer（原声）与 AudioTrack（滤波回放）。
/// - 原声：AVPlayer 直接播放视频音轨，支持 seek。
/// - 滤波：AVAudioEngine + AVAudioPlayerNode 调度滤波后的 PCM，带峰值归一化。
@MainActor
public final class AudioPlayer: ObservableObject {

    @Published public private(set) var isPlaying = false
    @Published public var playbackPosSec: Float = 0
    @Published public var durationSec: Float = 0

    private var avPlayer: AVPlayer?
    private var timeObserver: Any?
    private var engine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private var playbackEndHandler: (() -> Void)?

    public init() {}

    // 不实现 deinit：AVPlayer / AVAudioEngine 释放时会自动停止，
    // 时间观察者随 player 释放而失效。避免 @MainActor 隔离属性在非隔离 deinit 中被访问。

    // MARK: - 原声播放

    public func prepareOriginal(url: URL) {
        stop()
        let item = AVPlayerItem(url: url)
        avPlayer = AVPlayer(playerItem: item)
        durationSec = Float(item.asset.duration.seconds)

        let interval = CMTime(value: 1, timescale: 20) // 50ms 与原实现一致
        timeObserver = avPlayer?.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                self?.playbackPosSec = Float(time.seconds)
            }
        }
    }

    /// 从指定秒数开始播放原声
    public func playOriginal(from sec: Float) {
        guard let avPlayer else { return }
        let t = CMTime(seconds: Double(sec), preferredTimescale: 600)
        avPlayer.seek(to: t, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                self?.playbackPosSec = sec
                avPlayer.play()
                self?.isPlaying = true
            }
        }
    }

    // MARK: - 滤波播放

    /// 用滤波后的 PCM 从 startSec 开始播放。pcm 需已做 removeDC。
    /// peakGain 复刻原实现的 0.9/峰值、限制 1~10 倍。
    public func playFiltered(pcm: [Float], fs: Int, filter: NVHEngine.FilterType,
                             freq1: Float, freq2: Float, from startSec: Float) throws {
        stop()

        let filtered = NVHEngine.applyFilter(pcm, fs: fs, type: filter, cutoff1: freq1, cutoff2: freq2)
        guard !filtered.isEmpty else { return }

        let startSample = min(max(Int(startSec * Float(fs)), 0), filtered.count - 1)
        var peak: Float = 0
        for i in startSample..<filtered.count {
            let a = abs(filtered[i])
            if a > peak { peak = a }
        }
        let peakGain: Float = peak > 1e-6 ? min(max(0.9 / peak, 1), 10) : 1

        let format = AVAudioFormat(standardFormatWithSampleRate: Double(fs), channels: 1)!
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format,
                                            frameCapacity: AVAudioFrameCount(filtered.count - startSample)) else {
            return
        }
        buffer.frameLength = buffer.frameCapacity
        if let ch = buffer.floatChannelData {
            for i in 0..<Int(buffer.frameLength) {
                ch[0][i] = min(max(filtered[startSample + i] * peakGain, -1), 1)
            }
        }

        let eng = AVAudioEngine()
        let node = AVAudioPlayerNode()
        eng.attach(node)
        eng.connect(node, to: eng.mainMixerNode, format: format)
        try eng.start()

        node.scheduleBuffer(buffer, at: nil, options: [],
                            completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in
                if self?.playerNode === node {
                    self?.isPlaying = false
                    self?.playbackPosSec = 0
                    self?.playbackEndHandler?()
                }
            }
        }
        node.play()

        self.engine = eng
        self.playerNode = node
        self.isPlaying = true
        self.durationSec = Float(filtered.count) / Float(fs)
        self.playbackPosSec = startSec
    }

    public func onPlaybackEnd(_ handler: @escaping () -> Void) {
        playbackEndHandler = handler
    }

    // MARK: - 控制

    public func pause() {
        avPlayer?.pause()
        playerNode?.pause()
        isPlaying = false
    }

    public func resume() {
        if playerNode != nil && engine?.isRunning == true {
            playerNode?.play()
        } else {
            avPlayer?.play()
        }
        isPlaying = true
    }

    public func seek(to sec: Float) {
        let t = CMTime(seconds: Double(sec), preferredTimescale: 600)
        avPlayer?.seek(to: t, toleranceBefore: .zero, toleranceAfter: .zero)
        playbackPosSec = sec
        // 滤波模式不支持精确 seek，由界面重新触发 playFiltered
    }

    public func stop() {
        if let o = timeObserver { avPlayer?.removeTimeObserver(o); timeObserver = nil }
        avPlayer?.pause()
        avPlayer = nil
        playerNode?.stop()
        playerNode = nil
        engine?.stop()
        engine = nil
        isPlaying = false
        playbackPosSec = 0
    }
}
