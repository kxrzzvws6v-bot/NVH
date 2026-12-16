import SwiftUI
import AVFoundation
import Combine

/// 车型参数（元组无法被 SwiftUI 可靠观测，改用结构体）
public struct CarModel: Hashable {
    public var ratio: String
    public var radius: String
}

/// 界面状态与业务逻辑，对应 Kotlin 的 ProNVHViewModel
@MainActor
public final class NVHViewModel: ObservableObject {

    // 文件与分析
    @Published var videoURL: URL?
    @Published var showFilePicker = false
    @Published var isAnalyzing = false
    @Published var analysisProgress: Float = 0
    @Published var result: SpectrogramAnalyzer.Result?
    @Published var analysisError: String?

    // 车型
    @Published var carName = "默认车型"
    @Published var carModels: [String: CarModel] = ["默认车型": CarModel(ratio: "11.38", radius: "0.3262")]

    // 参数
    @Published var speed = "60.0"
    @Published var ratio = "11.38"
    @Published var radius = "0.3262"
    @Published var resHz = "10"
    @Published var modDt = "0.15"
    @Published var manualFvib = "427.0"
    @Published var overlapPercent = "50"
    @Published var windowType: NVHEngine.WindowType = .hanning
    @Published var colormapType: NVHColormap.ColormapType = .jetImproved
    @Published var applyAWeight = true
    @Published var filterType: NVHEngine.FilterType = .none
    @Published var filterFreq1 = "1000"
    @Published var filterFreq2 = "3000"

    // 坐标显示范围
    @Published var xMin = "0"; @Published var xMax = "4000"
    @Published var yMin = "0.0"; @Published var yMax = "20.0"
    @Published var cMin = "20"; @Published var cMax = "100"

    // 测量光标（归一化 0~1 坐标，相对频谱图主体）
    @Published var measureMode = false
    @Published var p1: CGPoint?
    @Published var p2: CGPoint?
    @Published var pickingP2 = false
    @Published var tapText = ""
    @Published var tapPos: CGPoint = .zero
    private var readoutTask: Task<Void, Never>?

    // 播放
    let player = AudioPlayer()
    @Published private(set) var cachedPCM: [Float]?
    @Published private(set) var cachedFS: Int = 0

    public init() {
        player.onPlaybackEnd { [weak self] in
            Task { @MainActor in self?.objectWillChange.send() }
        }
    }

    // MARK: - 计算属性（对应 Kotlin 的 nRPM/fBase/curOrder）

    var nRPM: Float {
        let s = Float(speed) ?? 0
        let r = Float(ratio) ?? 0
        let rad = Float(radius) ?? 0.1
        return rad > 0 ? (s * r) / (rad * 0.377) : 0
    }
    var fBase: Float { nRPM / 60 }
    var curOrder: Float { fBase > 0 ? (Float(manualFvib) ?? 0) / fBase : 0 }
    var modOrder: Float {
        let dt = Float(modDt) ?? 0
        let fm = dt > 0 ? 1 / dt : 0
        return fBase > 0 ? fm / fBase : 0
    }

    var deltaInfo: String {
        guard let p1, let p2 else { return "未测量" }
        let f1 = freqAt(p1.x), t1 = timeAt(p1.y)
        let f2 = freqAt(p2.x), t2 = timeAt(p2.y)
        return String(format: "P1:%.1fHz %.3fs\nP2:%.1fHz %.3fs\nΔF:%.1fHz ΔT:%.3fs",
                      f1, t1, f2, t2, abs(f1 - f2), abs(t1 - t2))
    }

    // 归一化坐标 → 实际频率/时间
    func freqAt(_ nx: CGFloat) -> Float {
        let lo = Float(xMin) ?? 0, hi = Float(xMax) ?? 4000
        return lo + Float(nx) * (hi - lo)
    }
    func timeAt(_ ny: CGFloat) -> Float {
        let lo = Float(yMin) ?? 0, hi = Float(yMax) ?? 20
        return lo + (1 - Float(ny)) * (hi - lo)
    }

    var frequencyRangeValid: Bool { (Float(xMax) ?? 0) > (Float(xMin) ?? 0) }
    var timeRangeValid: Bool { (Float(yMax) ?? 0) > (Float(yMin) ?? 0) }

    // MARK: - 操作

    func resetAxes() {
        xMin = "0"; xMax = "4000"
        yMin = "0.0"; yMax = "20.0"
        cMin = "20"; cMax = "100"
    }

    func loadVideo(url: URL) async {
        videoURL = url
        cachedPCM = nil
        cachedFS = 0
        result = nil
        player.stop()
        analysisError = nil
        await startAnalysis()
    }

    func clearVideo() {
        videoURL?.stopAccessingSecurityScopedResource()
        videoURL = nil
        cachedPCM = nil
        result = nil
        player.stop()
    }

    func startAnalysis() async {
        guard let url = videoURL else { return }
        isAnalyzing = true
        analysisProgress = 0
        player.stop()

        let cfg = SpectrogramAnalyzer.Config(
            resHz: Float(resHz) ?? 10,
            overlapPercent: Float(overlapPercent) ?? 50,
            window: windowType,
            applyAWeight: applyAWeight
        )
        do {
            let decoded = try await Task.detached(priority: .userInitiated) {
                try AudioLoader.decode(url: url)
            }.value
            cachedPCM = decoded.pcm
            cachedFS = decoded.sampleRate

            let progressHandler: (Float) -> Void = { p in
                Task { @MainActor in self.analysisProgress = p }
            }
            let res = await Task.detached(priority: .userInitiated) {
                SpectrogramAnalyzer.analyze(pcm: decoded.pcm, fs: decoded.sampleRate,
                                            config: cfg, progress: progressHandler)
            }.value
            result = res
            // 默认时间轴显示前 20 秒 / 频率 0~4000
            if Float(yMax) ?? 0 > res.maxTimeSec { yMax = String(format: "%.1f", res.maxTimeSec) }
            if Float(xMax) ?? 0 > res.maxFreqHz { xMax = String(format: "%.0f", res.maxFreqHz) }
        } catch {
            analysisError = error.localizedDescription
        }
        isAnalyzing = false
        analysisProgress = 1
    }

    func showReadout(_ text: String, at pos: CGPoint) {
        tapText = text
        tapPos = pos
        readoutTask?.cancel()
        readoutTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            tapText = ""
        }
    }

    // MARK: - 播放

    func togglePlayback() async {
        guard let url = videoURL, result != nil else { return }
        if player.isPlaying {
            player.pause()
            return
        }
        if filterType != .none {
            await playFiltered()
            return
        }
        if player.durationSec == 0 { player.prepareOriginal(url: url) }
        player.playOriginal(from: Float(yMin) ?? 0)
    }

    func playFiltered() async {
        guard let pcm = cachedPCM, cachedFS > 0 else {
            await startAnalysis()
            guard let pcm = cachedPCM else { return }
            await playFiltered(pcm: pcm)
            return
        }
        await playFiltered(pcm: pcm)
    }

    private func playFiltered(pcm: [Float]) async {
        do {
            try player.playFiltered(
                pcm: pcm, fs: cachedFS, filter: filterType,
                freq1: Float(filterFreq1) ?? 1000,
                freq2: Float(filterFreq2) ?? 3000,
                from: Float(yMin) ?? 0
            )
        } catch {
            analysisError = "滤波播放失败：\(error.localizedDescription)"
        }
    }

    func seek(to sec: Float) {
        player.seek(to: sec)
    }

    // MARK: - 车型管理

    func newCar() { carName = ""; ratio = ""; radius = "" }
    func saveCar() {
        guard !carName.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        carModels[carName] = CarModel(ratio: ratio, radius: radius)
    }
    func deleteCar() {
        guard carModels.removeValue(forKey: carName) != nil else { return }
        carName = ""; ratio = ""; radius = ""
    }
    func selectCar(_ name: String) {
        carName = name
        if let m = carModels[name] { ratio = m.ratio; radius = m.radius }
    }
}

// MARK: - 格式化工具

func fmt(_ v: Float, _ dec: Int) -> String {
    String(format: "%.\(dec)f", v)
}

func toTimeStr(_ sec: Float) -> String {
    let s = max(0, Int(sec))
    return "\(s / 60):\(String(format: "%02d", s % 60))"
}
