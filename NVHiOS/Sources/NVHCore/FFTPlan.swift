import Foundation

/// FFT 计划：预计算位反转表与各级旋转因子。
/// 对应 Kotlin: class FFTPlan(val n: Int)
/// 要求 n 为 2 的幂。
public final class FFTPlan {
    public let n: Int

    private let bitRev: [Int]
    private let cosTables: [[Float]]
    private let sinTables: [[Float]]

    public init(n: Int) {
        precondition(n >= 2 && (n & (n - 1)) == 0, "FFT length must be a power of two >= 2")
        self.n = n

        var rev = [Int](repeating: 0, count: n)
        var j = 0
        for i in 0..<n {
            rev[i] = j
            var m = n >> 1
            while m >= 1 && j >= m {
                j -= m
                m >>= 1
            }
            j += m
        }
        self.bitRev = rev

        var cosList: [[Float]] = []
        var sinList: [[Float]] = []
        var len = 2
        while len <= n {
            let half = len / 2
            var ct = [Float](repeating: 0, count: half)
            var st = [Float](repeating: 0, count: half)
            let ang = -2.0 * Double.pi / Double(len)
            let wr = Float(cos(ang))
            let wi = Float(sin(ang))
            var wRe: Float = 1
            var wIm: Float = 0
            for k in 0..<half {
                ct[k] = wRe
                st[k] = wIm
                let tmp = wRe * wr - wIm * wi
                wIm = wRe * wi + wIm * wr
                wRe = tmp
            }
            cosList.append(ct)
            sinList.append(st)
            len <<= 1
        }
        self.cosTables = cosList
        self.sinTables = sinList
    }

    /// 原地执行 FFT。re/im 长度必须等于 n。
    public func execute(re: inout [Float], im: inout [Float]) {
        precondition(re.count == n && im.count == n)

        for i in 0..<n {
            let j = bitRev[i]
            if i < j {
                re.swapAt(i, j)
                im.swapAt(i, j)
            }
        }

        var len = 2
        var stage = 0
        while len <= n {
            let ct = cosTables[stage]
            let st = sinTables[stage]
            let half = len / 2
            var i = 0
            while i < n {
                for k in 0..<half {
                    let uR = re[i + k]
                    let uI = im[i + k]
                    let vR = re[i + k + half] * ct[k] - im[i + k + half] * st[k]
                    let vI = re[i + k + half] * st[k] + im[i + k + half] * ct[k]
                    re[i + k] = uR + vR
                    im[i + k] = uI + vI
                    re[i + k + half] = uR - vR
                    im[i + k + half] = uI - vI
                }
                i += len
            }
            len <<= 1
            stage += 1
        }
    }
}
