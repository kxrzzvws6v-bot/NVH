import SwiftUI

/// 左侧参数面板，对应 Kotlin MainLayoutRoot 的左 Column
struct ControlPanel: View {
    @ObservedObject var vm: NVHViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text("NVH 专业分析终端")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.black)

                HStack(spacing: 4) {
                    Button("加载视频") { vm.showFilePicker = true }
                        .buttonStyle(SmallButtonStyle(color: Color(red: 0.20, green: 0.45, blue: 0.85)))
                    Button("清除") { vm.clearVideo() }
                        .buttonStyle(SmallButtonStyle(color: .gray))
                }

                SectionCard("1. 车型与执行") {
                    CarModelSelector(vm: vm)
                    HStack(spacing: 4) {
                        Field("df(Hz)", text: $vm.resHz)
                        Button {
                            Task { await vm.startAnalysis() }
                        } label: {
                            if vm.isAnalyzing {
                                HStack(spacing: 3) {
                                    ProgressView().scaleEffect(0.6)
                                    Text("\(Int(vm.analysisProgress * 100))%").font(.system(size: 8))
                                }
                            } else {
                                Text("分析").font(.system(size: 10))
                            }
                        }
                        .buttonStyle(SmallButtonStyle(color: Color(red: 0.20, green: 0.45, blue: 0.85)))
                        .disabled(vm.videoURL == nil || vm.isAnalyzing)
                        .frame(maxWidth: .infinity, minHeight: 34)
                    }
                    if let err = vm.analysisError {
                        Text(err).font(.system(size: 8)).foregroundColor(.red)
                    }
                }

                SectionCard("2. 信号参数") {
                    HStack(spacing: 4) {
                        Picker("窗", selection: $vm.windowType) {
                            Text("Hann").tag(NVHEngine.WindowType.hanning)
                            Text("Flat").tag(NVHEngine.WindowType.flatTop)
                            Text("Kais").tag(NVHEngine.WindowType.kaiser)
                            Text("B-H").tag(NVHEngine.WindowType.blackmanHarris)
                        }
                        .pickerStyle(.menu)
                        .font(.system(size: 9))
                        Picker("色", selection: $vm.colormapType) {
                            Text("Jet+").tag(NVHColormap.ColormapType.jetImproved)
                            Text("Viridis").tag(NVHColormap.ColormapType.viridis)
                            Text("Plasma").tag(NVHColormap.ColormapType.plasma)
                        }
                        .pickerStyle(.menu)
                        .font(.system(size: 9))
                    }
                    Toggle("A 计权", isOn: $vm.applyAWeight)
                        .font(.system(size: 9))
                        .toggleStyle(.switch)
                        .scaleEffect(0.8)
                }

                SectionCard("2b. 滤波回放") {
                    Picker("滤波", selection: $vm.filterType) {
                        Text("无").tag(NVHEngine.FilterType.none)
                        Text("低通").tag(NVHEngine.FilterType.lowpass)
                        Text("高通").tag(NVHEngine.FilterType.highpass)
                        Text("带通").tag(NVHEngine.FilterType.bandpass)
                    }
                    .pickerStyle(.menu)
                    .font(.system(size: 9))
                    if vm.filterType != .none {
                        Field("截止(Hz)", text: $vm.filterFreq1)
                        if vm.filterType == .bandpass { Field("上限(Hz)", text: $vm.filterFreq2) }
                    }
                }

                SectionCard("3. 坐标") {
                    AxisRow("频率", min: $vm.xMin, max: $vm.xMax)
                    AxisRow("时间", min: $vm.yMin, max: $vm.yMax)
                    AxisRow("颜色", min: $vm.cMin, max: $vm.cMax)
                    Button("重置") { vm.resetAxes() }
                        .buttonStyle(SmallButtonStyle(color: .gray))
                        .frame(maxWidth: .infinity, minHeight: 28)
                }

                SectionCard("4. 计算") {
                    HStack(spacing: 2) {
                        Field("车速", text: $vm.speed, bg: Color(red: 1, green: 0.98, blue: 0.76))
                        Field("速比", text: $vm.ratio)
                        Field("半径", text: $vm.radius)
                    }
                    HStack(spacing: 2) {
                        Field("Δt(s)", text: $vm.modDt)
                        Field("振频", text: $vm.manualFvib, bg: Color(red: 0.89, green: 0.95, blue: 1))
                    }
                }

                SectionCard("5. 结果") {
                    HStack(spacing: 2) {
                        ResultCell("转速", "\(fmt(vm.nRPM, 0))rpm", bg: Color(red: 1, green: 0.92, blue: 0.92))
                        ResultCell("基频", "\(fmt(vm.fBase, 2))Hz")
                    }
                    HStack(spacing: 2) {
                        ResultCell("故障阶次", fmt(vm.curOrder, 3), bg: Color(red: 1, green: 0.95, blue: 0.59))
                        ResultCell("调制阶次", fmt(vm.modOrder, 3))
                    }
                }

                Text(vm.deltaInfo)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.blue)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 4) {
                    Button("清除") {
                        vm.p1 = nil; vm.p2 = nil; vm.pickingP2 = false
                    }
                    .buttonStyle(SmallButtonStyle(color: .gray, foreground: .black))
                    Button(vm.measureMode ? "测量中" : "浏览") {
                        vm.measureMode.toggle()
                    }
                    .buttonStyle(SmallButtonStyle(
                        color: vm.measureMode ? Color(red: 0.9, green: 0.32, blue: 0) : .gray))
                }
            }
            .padding(8)
        }
        .background(Color.white)
    }
}

// MARK: - 小组件

struct SmallButtonStyle: ButtonStyle {
    let color: Color
    var foreground: Color = .white
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 9))
            .foregroundColor(foreground)
            .frame(maxWidth: .infinity, minHeight: 30)
            .background(configuration.isPressed ? color.opacity(0.7) : color)
            .cornerRadius(4)
    }
}

struct Field: View {
    let label: String
    @Binding var text: String
    var bg: Color = .clear

    // 允许 Field("标签", text: ...) 这种无 label: 标签的调用写法
    init(_ label: String, text: Binding<String>, bg: Color = .clear) {
        self.label = label
        self._text = text
        self.bg = bg
    }

    var body: some View {
        TextField(label, text: $text)
            .font(.system(size: 10))
            .textFieldStyle(.roundedBorder)
            .keyboardType(.decimalPad)
            .background(bg)
            .frame(minHeight: 34)
    }
}

struct AxisRow: View {
    let label: String
    @Binding var min: String
    @Binding var max: String

    // 允许 AxisRow("标签", min:..., max:...) 这种无 label: 标签的调用写法
    init(_ label: String, min: Binding<String>, max: Binding<String>) {
        self.label = label
        self._min = min
        self._max = max
    }

    var body: some View {
        HStack(spacing: 2) {
            Text(label).font(.system(size: 8)).frame(width: 26, alignment: .leading)
            Field("Min", text: $min)
            Field("Max", text: $max)
        }
    }
}

struct ResultCell: View {
    let label: String
    let value: String
    var bg: Color = .clear

    // 允许 ResultCell("标签", "值", bg:...) 这种无 label:/value: 标签的调用写法
    init(_ label: String, _ value: String, bg: Color = .clear) {
        self.label = label
        self.value = value
        self.bg = bg
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 7)).foregroundColor(.gray)
            Text(value).font(.system(size: 9, weight: .bold)).foregroundColor(.black)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(3)
        .background(bg)
    }
}

struct SectionCard<Content: View>: View {
    let title: String
    let content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 9, weight: .bold)).foregroundColor(.black)
            content
        }
        .padding(5)
        .background(Color(red: 0.94, green: 0.95, blue: 0.96))
        .cornerRadius(4)
    }
}

struct CarModelSelector: View {
    @ObservedObject var vm: NVHViewModel
    @State private var showMenu = false
    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 2) {
                Field("车型", text: $vm.carName)
                Button("▼") { showMenu.toggle() }
                    .font(.system(size: 8))
                    .frame(width: 28, height: 30)
                    .background(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.gray.opacity(0.4), lineWidth: 0.5))
            }
            .overlay(alignment: .top) {
                if showMenu {
                    VStack(spacing: 0) {
                        ForEach(Array(vm.carModels.keys.sorted()), id: \.self) { name in
                            Button(name) { vm.selectCar(name); showMenu = false }
                                .font(.system(size: 9))
                                .foregroundColor(.black)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 4)
                            Divider()
                        }
                    }
                    .background(Color.white)
                    .cornerRadius(4)
                    .shadow(radius: 2)
                    .zIndex(10)
                    .offset(y: 60)
                }
            }
            HStack(spacing: 3) {
                Button("新建") { vm.newCar() }.buttonStyle(SmallButtonStyle(color: Color(red: 0.3, green: 0.7, blue: 0.3)))
                Button("保存") { vm.saveCar() }.buttonStyle(SmallButtonStyle(color: Color(red: 0.1, green: 0.45, blue: 0.83)))
                Button("删除") { vm.deleteCar() }.buttonStyle(SmallButtonStyle(color: Color(red: 0.9, green: 0.25, blue: 0.25)))
            }
        }
    }
}
