import Foundation

/// 信号处理引擎，对应 Kotlin: object NVHEngine
public enum NVHEngine {

    public enum WindowType: String, CaseIterable, Sendable {
        case hanning
        case flatTop
        case kaiser
        case blackmanHarris
    }

    public enum FilterType: String, CaseIterable, Sendable {
        case none
        case lowpass
        case highpass
        case bandpass
    }

    /// buildWindow 的返回值：窗系数、系数和、系数平方和
    public struct Window {
        public let w: [Float]
        public let sum: Float
        public let sumSq: Float
        public init(w: [Float], sum: Float, sumSq: Float) {
            self.w = w
            self.sum = sum
            self.sumSq = sumSq
        }
    }

    public static func buildWindow(nFFT: Int, type: WindowType) -> Window {
        var w = [Float](repeating: 0, count: nFFT)
        switch type {
        case .hanning:
            if nFFT > 1 {
                for i in 0..<nFFT {
                    let t = 2.0 * Double.pi * Double(i) / Double(nFFT - 1)
                    w[i] = Float(0.5 * (1.0 - cos(t)))
                }
            }
        case .flatTop:
            let a0: Float = 0.21557895
            let a1: Float = 0.41663158
            let a2: Float = 0.27726316
            let a3: Float = 0.08357895
            let a4: Float = 0.00694737
            if nFFT > 1 {
                for i in 0..<nFFT {
                    let t = 2.0 * Double.pi * Double(i) / Double(nFFT - 1)
                    w[i] = Float(Double(a0) - Double(a1) * cos(t) + Double(a2) * cos(2 * t)
                                 - Double(a3) * cos(3 * t) + Double(a4) * cos(4 * t))
                }
            }
        case .kaiser:
            let beta = 7.0
            let i0Beta = besselI0(beta)
            if nFFT > 1 {
                for i in 0..<nFFT {
                    let ratio = 2.0 * Double(i) / Double(nFFT - 1) - 1.0
                    let arg = beta * sqrt(1.0 - ratio * ratio)
                    w[i] = Float(besselI0(arg) / i0Beta)
                }
            }
        case .blackmanHarris:
            if nFFT > 1 {
                for i in 0..<nFFT {
                    let t = 2.0 * Double.pi * Double(i) / Double(nFFT - 1)
                    w[i] = Float(0.35875 - 0.48829 * cos(t) + 0.14128 * cos(2 * t) - 0.01168 * cos(3 * t))
                }
            }
        }

        var s: Float = 0
        var sq: Float = 0
        for v in w {
            s += v
            sq += v * v
        }
        return Window(w: w, sum: s, sumSq: sq)
    }

    /// 修正贝塞尔函数 I0（级数展开，对应 Kotlin besselI0）
    public static func besselI0(_ x: Double) -> Double {
        var sum = 1.0
        var term = 1.0
        let halfX = x / 2.0
        for k in 1...20 {
            let r = halfX / Double(k)
            term *= r * r
            sum += term
            if term < 1e-12 { break }
        }
        return sum
    }

    /// A 计权，对应 Kotlin aWeight(f: Float): Float
    public static func aWeight(_ f: Float) -> Float {
        if f < 15 { return -60 }
        let f2 = f * f
        let f4 = f2 * f2
        let a = Float(pow(Double(12194), 2)) * f4
        let b0 = f2 + Float(pow(Double(20.6), 2))
        let b1 = sqrt((f2 + Float(pow(Double(107.7), 2))) * (f2 + Float(pow(Double(737.9), 2))))
        let b2 = f2 + Float(pow(Double(12194), 2))
        let ra = a / (b0 * b1 * b2)
        let raClamped = max(ra, Float(1e-10))
        return 20 * Float(log10(Double(raClamped))) + 2
    }

    /// 计算频谱（dB），对应 Kotlin computeSpectrum
    public static func computeSpectrum(
        frame: [Float],
        window: [Float],
        s1: Float,
        fs: Int,
        nBins: Int,
        applyAWeight: Bool,
        fftPlan: FFTPlan
    ) -> [Float] {
        let nFFT = frame.count
        var re = [Float](repeating: 0, count: nFFT)
        var im = [Float](repeating: 0, count: nFFT)
        for i in 0..<nFFT {
            re[i] = frame[i] * window[i]
        }
        fftPlan.execute(re: &re, im: &im)

        var out = [Float](repeating: 0, count: nBins)
        for c in 0..<nBins {
            let f = Float(c) * (Float(fs) / Float(nFFT))
            let s: Float = (c == 0 || c == nFFT / 2) ? 1 : 2
            let mag = s * sqrt(re[c] * re[c] + im[c] * im[c]) / s1
            let magClamped = max(mag, Float(1e-12))
            let rawDb = 20 * Float(log10(Double(magClamped)))
            out[c] = applyAWeight ? rawDb + aWeight(f) : rawDb
        }
        return out
    }

    /// 去直流分量，对应 Kotlin removeDC
    public static func removeDC(_ signal: [Float]) -> [Float] {
        guard !signal.isEmpty else { return [] }
        var acc = 0.0
        for v in signal { acc += Double(v) }
        let mean = Float(acc / Double(signal.count))
        return signal.map { $0 - mean }
    }

    /// 单级 biquad，对应 Kotlin biquad
    public static func biquad(
        _ x: [Float],
        b0: Float, b1: Float, b2: Float, a1: Float, a2: Float
    ) -> [Float] {
        let n = x.count
        var y = [Float](repeating: 0, count: n)
        if n >= 1 { y[0] = b0 * x[0] }
        if n >= 2 { y[1] = b0 * x[1] + b1 * x[0] - a1 * y[0] }
        if n >= 3 {
            for i in 2..<n {
                y[i] = b0 * x[i] + b1 * x[i - 1] + b2 * x[i - 2] - a1 * y[i - 1] - a2 * y[i - 2]
            }
        }
        return y
    }

    /// Butterworth 滤波 + RMS 归一化，对应 Kotlin applyFilter
    public static func applyFilter(
        _ signal: [Float],
        fs: Int,
        type: FilterType,
        cutoff1: Float,
        cutoff2: Float
    ) -> [Float] {
        if type == .none { return signal }

        let hiLimit = Float(fs) * 0.45
        let fc = min(max(cutoff1, 20), hiLimit)
        let norm = 2 * Float.pi * fc / Float(fs)
        let qs: [Float] = [0.5176, 0.7071, 1.9319]

        var out: [Float] = signal
        switch type {
        case .none:
            break
        case .lowpass, .highpass:
            for q in qs {
                let w0 = tan(norm / 2)
                let w0sq = w0 * w0
                let a0 = 1 + w0 / q + w0sq
                let a1 = 2 * (w0sq - 1) / a0
                let a2 = (1 - w0 / q + w0sq) / a0
                if type == .lowpass {
                    let b0 = w0sq / a0
                    out = biquad(out, b0: b0, b1: 2 * b0, b2: b0, a1: a1, a2: a2)
                } else {
                    let b0 = 1 / a0
                    out = biquad(out, b0: b0, b1: -2 * b0, b2: b0, a1: a1, a2: a2)
                }
            }
        case .bandpass:
            let fc2 = min(max(cutoff2, 20), hiLimit)
            var tmp: [Float] = signal
            for q in qs {
                let w0 = tan(Float.pi * fc2 / Float(fs))
                let w0sq = w0 * w0
                let a0 = 1 + w0 / q + w0sq
                let b0 = w0sq / a0
                let a1 = 2 * (w0sq - 1) / a0
                let a2 = (1 - w0 / q + w0sq) / a0
                tmp = biquad(tmp, b0: b0, b1: 2 * b0, b2: b0, a1: a1, a2: a2)
            }
            for q in qs {
                let w0 = tan(Float.pi * fc / Float(fs))
                let w0sq = w0 * w0
                let a0 = 1 + w0 / q + w0sq
                let b0 = 1 / a0
                let a1 = 2 * (w0sq - 1) / a0
                let a2 = (1 - w0 / q + w0sq) / a0
                tmp = biquad(tmp, b0: b0, b1: -2 * b0, b2: b0, a1: a1, a2: a2)
            }
            out = tmp
        }

        // RMS 归一化：补偿滤波衰减
        var inSq: Float = 0
        for v in signal { inSq += v * v }
        let rmsIn = sqrt(inSq / Float(signal.count))
        var outSq: Float = 0
        for v in out { outSq += v * v }
        let rmsOut = sqrt(outSq / Float(out.count))
        let gain: Float = rmsOut > 1e-6 ? min(max(rmsIn / rmsOut, 0.5), 3) : 1
        return out.map { min(max($0 * gain, -1), 1) }
    }
}
