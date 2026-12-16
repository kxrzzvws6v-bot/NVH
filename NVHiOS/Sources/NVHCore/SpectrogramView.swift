import SwiftUI
import CoreGraphics

/// 右侧频谱图视图：时间轴 + 频谱主体 + 色标 + 频率轴 + 播放控制
struct SpectrogramView: View {
    @ObservedObject var vm: NVHViewModel

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    TimeAxis(vm: vm)
                        .frame(width: 34)
                    ZStack {
                        Color.black
                        if let result = vm.result {
                            SpectrogramImage(vm: vm, result: result)
                        } else {
                            Text(vm.analysisError ?? (vm.isAnalyzing ? "分析中…" : "加载视频后点击分析"))
                                .font(.system(size: 11))
                                .foregroundColor(.gray)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { value in handleDrag(value, in: geo.size) }
                        .onEnded { _ in vm.pickingP2.toggle() })
                    ColorBar(vm: vm)
                        .frame(width: 34)
                }
                .frame(maxHeight: .infinity)
                FreqAxis(vm: vm)
                    .frame(height: 22)
                if vm.videoURL != nil && vm.result != nil {
                    PlaybackBar(vm: vm)
                        .frame(height: 34)
                }
            }
            .padding(6)
        }
    }

    private func handleDrag(_ value: DragGesture.Value, in size: CGSize) {
        // 坐标系换算：频谱主体区域约等于整个右侧区域减去轴宽
        let w = size.width - 34 - 34 - 12
        let h = size.height - 22 - 34 - 12
        guard w > 0, h > 0 else { return }
        let pos = CGPoint(x: min(max(value.location.x - 40, 0), w) / w,
                          y: min(max(value.location.y - 6, 0), h) / h)
        if vm.p1 != nil && vm.p2 != nil && !vm.measureMode {
            let d1 = distance(pos, vm.p1!), d2 = distance(pos, vm.p2!)
            vm.pickingP2 = d2 < d1
        }
        if !vm.pickingP2 { vm.p1 = pos } else { vm.p2 = pos }
        vm.showReadout("\(fmt(vm.freqAt(pos.x),1))Hz \(fmt(vm.timeAt(pos.y),3))s", at: pos)
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }
}

// MARK: - 频谱位图（离屏渲染，性能热点）

struct SpectrogramImage: View {
    @ObservedObject var vm: NVHViewModel
    let result: SpectrogramAnalyzer.Result

    var body: some View {
        GeometryReader { geo in
            if let cgImage = render(width: max(Int(geo.size.width), 1),
                                    height: max(Int(geo.size.height), 1)) {
                Image(cgImage, scale: 1, label: Text("频谱图"))
                    .resizable()
                    .interpolation(.none)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .overlay(CursorOverlay(vm: vm))
            }
        }
    }

    /// 复刻 Kotlin buildSpectrogramBitmap：双线性插值 + colormap 查表。
    /// 逐像素填充 UInt32 像素缓冲，一次生成 CGImage。
    private func render(width: Int, height: Int) -> CGImage? {
        let data = result.rows
        guard !data.isEmpty, let dC = data.first?.count, dC > 0 else { return nil }

        let fMin = Float(vm.xMin) ?? 0
        let fMax = Float(vm.xMax) ?? 4000
        let tMin = Float(vm.yMin) ?? 0
        let tMax = Float(vm.yMax) ?? 20
        let cMin = Float(vm.cMin) ?? 20
        let cMax = Float(vm.cMax) ?? 100
        let calOff: Float = 120
        let dR = data.count
        guard fMax > fMin, tMax > tMin, cMax > cMin else { return nil }
        let cmap = vm.colormapType

        var pixels = [UInt32](repeating: 0, count: width * height)
        for i in 0..<height {
            let tNorm = Float(height - 1 - i) / Float(height - 1)
            let pT = tMin + tNorm * (tMax - tMin)
            let rF = min(max(pT / result.maxTimeSec * Float(dR), 0), Float(dR - 1))
            let r0 = min(Int(rF), dR - 1)
            let r1 = min(r0 + 1, dR - 1)
            let rAlpha = rF - Float(r0)
            let row0 = data[r0], row1 = data[r1]
            for j in 0..<width {
                let pF = fMin + (Float(j) / Float(width - 1)) * (fMax - fMin)
                let cF = min(max(pF / result.maxFreqHz * Float(dC), 0), Float(dC - 1))
                let c0 = min(Int(cF), dC - 1)
                let c1 = min(c0 + 1, dC - 1)
                let cAlpha = cF - Float(c0)
                let v00 = row0[c0], v01 = row0[c1], v10 = row1[c0], v11 = row1[c1]
                let interp = v00 * (1 - rAlpha) * (1 - cAlpha)
                           + v01 * (1 - rAlpha) * cAlpha
                           + v10 * rAlpha * (1 - cAlpha)
                           + v11 * rAlpha * cAlpha
                let norm = min(max((interp + calOff - cMin) / (cMax - cMin), 0), 1)
                pixels[i * width + j] = NVHColormap.getColor(norm, cmap)
            }
        }

        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: &pixels, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue) else {
            return nil
        }
        return ctx.makeImage()
    }
}

// MARK: - 光标叠加层

struct CursorOverlay: View {
    @ObservedObject var vm: NVHViewModel
    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let p1 = vm.p1 { CursorMark(pos: p1, size: geo.size, label: "P1", vm: vm) }
                if let p2 = vm.p2 { CursorMark(pos: p2, size: geo.size, label: "P2", vm: vm) }
                if vm.player.isPlaying,
                   vm.player.playbackPosSec >= (Float(vm.yMin) ?? 0),
                   vm.player.playbackPosSec <= (Float(vm.yMax) ?? 20) {
                    let tMin = Float(vm.yMin) ?? 0, tMax = Float(vm.yMax) ?? 20
                    let y = (1 - CGFloat((vm.player.playbackPosSec - tMin) / (tMax - tMin))) * geo.size.height
                    Rectangle()
                        .fill(Color(red: 0.31, green: 0.76, blue: 0.97))
                        .frame(height: 2)
                        .position(x: geo.size.width / 2, y: y)
                }
                if !vm.tapText.isEmpty {
                    Text(vm.tapText)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.white)
                        .padding(4)
                        .background(Color.black.opacity(0.75))
                        .cornerRadius(4)
                        .position(x: min(vm.tapPos.x * geo.size.width + 40, geo.size.width - 60),
                                  y: max(vm.tapPos.y * geo.size.height - 10, 12))
                }
            }
            .allowsHitTesting(false)
        }
    }
}

struct CursorMark: View {
    let pos: CGPoint
    let size: CGSize
    let label: String
    @ObservedObject var vm: NVHViewModel
    var body: some View {
        ZStack {
            Rectangle().fill(Color.white.opacity(0.8))
                .frame(width: 1, height: size.height)
                .position(x: pos.x * size.width, y: size.height / 2)
            Rectangle().fill(Color.white.opacity(0.8))
                .frame(width: size.width, height: 1)
                .position(x: size.width / 2, y: pos.y * size.height)
            Text("\(label) \(fmt(vm.freqAt(pos.x),1))Hz \(fmt(vm.timeAt(pos.y),3))s")
                .font(.system(size: 8, weight: .bold))
                .foregroundColor(Color(red: 0.31, green: 0.76, blue: 0.97))
                .padding(3)
                .background(Color.black.opacity(0.7))
                .cornerRadius(3)
                .position(x: min(pos.x * size.width + 50, size.width - 70),
                          y: pos.y > 0.5 ? max(pos.y * size.height - 20, 10) : pos.y * size.height + 20)
        }
    }
}

// MARK: - 轴与色标

struct TimeAxis: View {
    @ObservedObject var vm: NVHViewModel
    var body: some View {
        GeometryReader { geo in
            ForEach(0...5, id: \.self) { i in
                timeTick(i, height: geo.size.height)
            }
        }
    }

    // 拆出独立函数，避免编译器在 ForEach 闭包内对复杂表达式类型检查超时
    private func timeTick(_ i: Int, height: CGFloat) -> some View {
        let yMin = Float(vm.yMin) ?? 0
        let yMax = Float(vm.yMax) ?? 20
        let t = yMin + Float(i) / 5 * (yMax - yMin)
        let r = CGFloat(i) / 5
        return Text(fmt(t, 1))
            .font(.system(size: 8))
            .foregroundColor(.white)
            .position(x: 16, y: height - r * height - 6)
    }
}

struct FreqAxis: View {
    @ObservedObject var vm: NVHViewModel
    var body: some View {
        GeometryReader { geo in
            ForEach(0...8, id: \.self) { i in
                freqTick(i, width: geo.size.width)
            }
        }
    }

    private func freqTick(_ i: Int, width: CGFloat) -> some View {
        let xMin = Float(vm.xMin) ?? 0
        let xMax = Float(vm.xMax) ?? 4000
        let f = xMin + Float(i) / 8 * (xMax - xMin)
        let label = f >= 1000 ? "\(fmt(f / 1000, 1))k" : "\(Int(f))"
        let r = CGFloat(i) / 8
        return Text(label)
            .font(.system(size: 8))
            .foregroundColor(.white)
            .position(x: r * width, y: 10)
    }
}

struct ColorBar: View {
    @ObservedObject var vm: NVHViewModel
    var body: some View {
        VStack(spacing: 2) {
            Text(vm.cMax).font(.system(size: 7)).foregroundColor(.white)
            GeometryReader { geo in
                ZStack {
                    ForEach(0..<max(Int(geo.size.height), 1), id: \.self) { i in
                        let v = 1 - CGFloat(i) / geo.size.height
                        Rectangle()
                            .fill(Color(ci: NVHColormap.getColor(Float(v), vm.colormapType)))
                            .frame(height: 1)
                            .position(x: geo.size.width / 2, y: CGFloat(i) + 0.5)
                    }
                }
            }
            Text("dB").font(.system(size: 7)).foregroundColor(.gray)
            Text(vm.cMin).font(.system(size: 7)).foregroundColor(.white)
        }
    }
}

struct PlaybackBar: View {
    @ObservedObject var vm: NVHViewModel
    var body: some View {
        HStack(spacing: 4) {
            Button {
                Task { await vm.togglePlayback() }
            } label: {
                Image(systemName: vm.player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 12))
                    .foregroundColor(.white)
            }
            .frame(width: 28, height: 28)
            Text("\(toTimeStr(vm.player.playbackPosSec)) / \(toTimeStr(vm.player.durationSec))")
                .font(.system(size: 8))
                .foregroundColor(Color(white: 0.7))
            Slider(value: Binding(
                get: { vm.player.durationSec > 0 ? vm.player.playbackPosSec / vm.player.durationSec : 0 },
                set: { fraction in vm.seek(to: fraction * vm.player.durationSec) }
            ), in: 0...1)
            .accentColor(Color(red: 0.31, green: 0.76, blue: 0.97))
        }
        .padding(.horizontal, 6)
        .background(Color(white: 0.13))
        .cornerRadius(4)
    }
}

// MARK: - UIColor 辅助

extension Color {
    init(ci: UInt32) {
        let a = CGFloat((ci >> 24) & 0xFF) / 255
        let r = CGFloat((ci >> 16) & 0xFF) / 255
        let g = CGFloat((ci >> 8) & 0xFF) / 255
        let b = CGFloat(ci & 0xFF) / 255
        self.init(red: r, green: g, blue: b, opacity: a)
    }
}
