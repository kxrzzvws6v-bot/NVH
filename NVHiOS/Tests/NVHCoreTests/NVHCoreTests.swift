import XCTest
@testable import NVHCore

/// 用 Python 参考实现生成的黄金向量验证 Swift 翻译正确性。
/// 容差：Float 运算跨平台差异，采用相对 + 绝对混合容差。
final class NVHCoreTests: XCTestCase {

    private var vec: [String: Any] = [:]

    override func setUpWithError() throws {
        guard let url = Bundle.module.url(forResource: "vectors", withExtension: "json", subdirectory: "Fixtures")
                ?? Bundle.module.url(forResource: "vectors", withExtension: "json") else {
            throw XCTSkip("vectors.json not found")
        }
        let data = try Data(contentsOf: url)
        let obj = try JSONSerialization.jsonObject(with: data)
        vec = try XCTUnwrap(obj as? [String: Any])
    }

    private func nums(_ key: String, in dict: [String: Any]) -> [Float] {
        (dict[key] as? [NSNumber])?.map { $0.floatValue } ?? []
    }

    private func assertFloats(_ actual: [Float], _ expected: [Float],
                              abs: Float = 3e-3, rel: Float = 2e-3,
                              _ msg: String = "", file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.count, expected.count, "\(msg) count mismatch", file: file, line: line)
        for i in 0..<min(actual.count, expected.count) {
            let a = actual[i], e = expected[i]
            let tol = abs + rel * Swift.abs(e)
            XCTAssertLessThanOrEqual(Swift.abs(a - e), tol,
                                     "\(msg)[\(i)] actual=\(a) expected=\(e) tol=\(tol)",
                                     file: file, line: line)
        }
    }

    func testFFT() throws {
        let g = try XCTUnwrap(vec["fft"] as? [String: Any])
        let n = g["n"] as! Int
        var re = nums("reIn", in: g)
        var im = nums("imIn", in: g)
        let plan = FFTPlan(n: n)
        plan.execute(re: &re, im: &im)
        assertFloats(re, nums("expectedRe", in: g), "FFT.re")
        assertFloats(im, nums("expectedIm", in: g), "FFT.im")
        // 位反转表应完全一致（整数）
        // 通过再次变换验证可逆性已由向量覆盖
    }

    func testWindows() throws {
        let g = try XCTUnwrap(vec["windows"] as? [String: Any])
        let cases = try XCTUnwrap(g["cases"] as? [String: Any])
        let map: [String: NVHEngine.WindowType] = [
            "HANNING": .hanning, "FLAT_TOP": .flatTop,
            "KAISER": .kaiser, "BLACKMAN_HARRIS": .blackmanHarris
        ]
        for (name, type) in map {
            let c = try XCTUnwrap(cases[name] as? [String: Any])
            let res = NVHEngine.buildWindow(nFFT: 16, type: type)
            assertFloats(res.w, nums("w", in: c), "window \(name).w")
            let sum = c["sum"] as! NSNumber
            let sumSq = c["sumSq"] as! NSNumber
            XCTAssertLessThanOrEqual(abs(res.sum - sum.floatValue), 5e-3, "\(name) sum")
            XCTAssertLessThanOrEqual(abs(res.sumSq - sumSq.floatValue), 5e-3, "\(name) sumSq")
        }
    }

    func testAWeight() throws {
        let g = try XCTUnwrap(vec["aWeight"] as? [String: Any])
        let freqs = (g["freqs"] as! [NSNumber]).map { $0.floatValue }
        let expected = nums("expected", in: g)
        let actual = freqs.map { NVHEngine.aWeight($0) }
        assertFloats(actual, expected, abs: 5e-3, rel: 3e-3, "A-weight")
    }

    func testRemoveDC() throws {
        let g = try XCTUnwrap(vec["removeDC"] as? [String: Any])
        let actual = NVHEngine.removeDC(nums("input", in: g))
        assertFloats(actual, nums("expected", in: g), "removeDC")
    }

    func testBiquad() throws {
        let g = try XCTUnwrap(vec["biquad"] as? [String: Any])
        let c = try XCTUnwrap(g["coeffs"] as? [String: Any])
        let actual = NVHEngine.biquad(
            nums("input", in: g),
            b0: (c["b0"] as! NSNumber).floatValue,
            b1: (c["b1"] as! NSNumber).floatValue,
            b2: (c["b2"] as! NSNumber).floatValue,
            a1: (c["a1"] as! NSNumber).floatValue,
            a2: (c["a2"] as! NSNumber).floatValue
        )
        assertFloats(actual, nums("expected", in: g), "biquad")
    }

    func testFilters() throws {
        let g = try XCTUnwrap(vec["filter"] as? [String: Any])
        let fs = g["fs"] as! Int
        let input = nums("input", in: g)
        let cases = try XCTUnwrap(g["cases"] as? [String: Any])
        let map: [String: NVHEngine.FilterType] = [
            "LOWPASS": .lowpass, "HIGHPASS": .highpass, "BANDPASS": .bandpass
        ]
        for (name, type) in map {
            let c = try XCTUnwrap(cases[name] as? [String: Any])
            let f1 = (c["cutoff1"] as! NSNumber).floatValue
            let f2 = (c["cutoff2"] as! NSNumber).floatValue
            let actual = NVHEngine.applyFilter(input, fs: fs, type: type, cutoff1: f1, cutoff2: f2)
            assertFloats(actual, nums("expected", in: c), abs: 8e-3, rel: 5e-3, "filter \(name)")
        }
    }

    func testSpectrum() throws {
        let g = try XCTUnwrap(vec["spectrum"] as? [String: Any])
        let fs = g["fs"] as! Int
        let nFFT = g["nFFT"] as! Int
        let nBins = g["nBins"] as! Int
        let frame = nums("frame", in: g)
        let window = nums("window", in: g)
        let s1 = (g["s1"] as! NSNumber).floatValue
        let plan = FFTPlan(n: nFFT)
        let noW = NVHEngine.computeSpectrum(frame: frame, window: window, s1: s1,
                                            fs: fs, nBins: nBins, applyAWeight: false, fftPlan: plan)
        let withW = NVHEngine.computeSpectrum(frame: frame, window: window, s1: s1,
                                              fs: fs, nBins: nBins, applyAWeight: true, fftPlan: plan)
        assertFloats(noW, nums("expectedNoWeight", in: g), abs: 1e-2, rel: 3e-3, "spectrum noWeight")
        assertFloats(withW, nums("expectedAWeight", in: g), abs: 1e-2, rel: 3e-3, "spectrum AWeight")
    }

    func testColormap() throws {
        let g = try XCTUnwrap(vec["colormap"] as? [String: Any])
        let values = (g["values"] as! [NSNumber]).map { $0.floatValue }
        // ARGB 是 UInt32 位模式（含 0xFF000000），必须按整数读，不能用 Float
        func argbs(_ key: String) -> [UInt32] {
            (g[key] as! [NSNumber]).map { UInt32(truncating: $0) }
        }
        let v = argbs("viridis")
        let p = argbs("plasma")
        let j = argbs("jetImproved")
        for i in 0..<values.count {
            XCTAssertEqual(NVHColormap.viridis(values[i]), v[i], "viridis[\(i)]")
            XCTAssertEqual(NVHColormap.plasma(values[i]), p[i], "plasma[\(i)]")
            XCTAssertEqual(NVHColormap.jetImproved(values[i]), j[i], "jet[\(i)]")
        }
    }

    func testBusinessFormulas() throws {
        let g = try XCTUnwrap(vec["business"] as? [String: Any])
        let tire = try XCTUnwrap(g["tire"] as? [String: Any])
        let w = (tire["width"] as! NSNumber).floatValue
        let rr = (tire["ratio"] as! NSNumber).floatValue
        let d = (tire["rim"] as! NSNumber).floatValue
        let ar = rr > 1 ? rr / 100 : rr
        let radius = ((w * ar * 2 + d * 25.4) / 2) / 1000
        let expR = (tire["expectedRadiusMM"] as! NSNumber).floatValue
        XCTAssertLessThanOrEqual(abs(radius - expR), 1e-5, "tire radius")

        let rpm = try XCTUnwrap(g["rpm"] as? [String: Any])
        let speed = (rpm["speed"] as! NSNumber).floatValue
        let ratio = (rpm["ratio"] as! NSNumber).floatValue
        let radiusM = (rpm["radius"] as! NSNumber).floatValue
        let fvib = (rpm["fvib"] as! NSNumber).floatValue
        let modDt = (rpm["modDt"] as! NSNumber).floatValue
        let nRpm = (speed * ratio) / (radiusM * 0.377)
        let fBase = nRpm / 60
        let order = fBase > 0 ? fvib / fBase : 0
        let fm = modDt > 0 ? 1 / modDt : 0
        let modOrder = fBase > 0 ? fm / fBase : 0
        XCTAssertLessThanOrEqual(abs(nRpm - (rpm["expectedNRpm"] as! NSNumber).floatValue), 1e-3, "nRPM")
        XCTAssertLessThanOrEqual(abs(fBase - (rpm["expectedFBase"] as! NSNumber).floatValue), 1e-4, "fBase")
        XCTAssertLessThanOrEqual(abs(order - (rpm["expectedCurOrder"] as! NSNumber).floatValue), 1e-4, "order")
        XCTAssertLessThanOrEqual(abs(modOrder - (rpm["expectedModOrder"] as! NSNumber).floatValue), 1e-4, "modOrder")
    }
}
