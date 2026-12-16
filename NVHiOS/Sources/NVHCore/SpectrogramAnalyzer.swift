import Foundation

/// 频谱分析管线，替代 Kotlin ViewModel.startAnalysis 中的计算部分。
/// 输入连续 PCM，输出二维频谱（行=时间，列=频率 bin）。
public enum SpectrogramAnalyzer {

    public struct Config {
        public var resHz: Float          // 频率分辨率 df
        public var overlapPercent: Float // 重叠百分比
        public var window: NVHEngine.WindowType
        public var applyAWeight: Bool
        public init(resHz: Float = 10, overlapPercent: Float = 50,
                    window: NVHEngine.WindowType = .hanning, applyAWeight: Bool = true) {
            self.resHz = resHz
            self.overlapPercent = overlapPercent
            self.window = window
            self.applyAWeight = applyAWeight
        }
    }

    public struct Result {
        public let rows: [[Float]]   // [时间行][频率 bin]
        public let sampleRate: Int
        public let maxFreqHz: Float
        public let maxTimeSec: Float
        public let nFFT: Int
        public init(rows: [[Float]], sampleRate: Int, maxFreqHz: Float, maxTimeSec: Float, nFFT: Int) {
            self.rows = rows
            self.sampleRate = sampleRate
            self.maxFreqHz = maxFreqHz
            self.maxTimeSec = maxTimeSec
            self.nFFT = nFFT
        }
    }

    /// 后台线程执行；progress 回调在主线程之外的分析线程触发（约每 10% 一次）。
    /// 短场景（≤3min）直接一次性算完，峰值内存约 60MB，见 README。
    public static func analyze(
        pcm: [Float],
        fs: Int,
        config: Config,
        progress: ((Float) -> Void)? = nil
    ) -> Result {
        let df = config.resHz > 0 ? config.resHz : 10
        var nFFT = 2
        while Float(nFFT) < Float(fs) / df { nFFT <<= 1 }
        nFFT = min(max(nFFT, 2), 1 << 20)

        let overlap = min(max(config.overlapPercent, 0), 95) / 100
        let step = max(Int((1 - overlap) * Float(nFFT)), 1)

        let win = NVHEngine.buildWindow(nFFT: nFFT, type: config.window)
        let maxFreq = min(Float(fs) / 2, 20000)
        let binHz = Float(fs) / Float(nFFT)
        let nBins = min(max(Int(maxFreq / binHz), 1), nFFT / 2)

        let totalRows = pcm.count > nFFT ? (pcm.count - nFFT) / step : 0
        let rows = max(totalRows, 1)
        let reportEvery = max(rows / 10, 1)

        let plan = FFTPlan(n: nFFT)
        var out = [[Float]]()
        out.reserveCapacity(rows)

        for r in 0..<rows {
            let base = r * step
            var frame = [Float](repeating: 0, count: nFFT)
            if base + nFFT <= pcm.count {
                for i in 0..<nFFT { frame[i] = pcm[base + i] }
            }
            let row = NVHEngine.computeSpectrum(
                frame: frame, window: win.w, s1: win.sum, fs: fs,
                nBins: nBins, applyAWeight: config.applyAWeight, fftPlan: plan
            )
            out.append(row)
            if r % reportEvery == 0 { progress?(Float(r) / Float(rows)) }
        }
        progress?(1)

        let maxTime = (Float(rows) * Float(step) + Float(nFFT)) / Float(fs)
        return Result(rows: out, sampleRate: fs, maxFreqHz: maxFreq,
                      maxTimeSec: maxTime, nFFT: nFFT)
    }
}
