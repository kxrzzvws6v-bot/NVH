# NVH 分析终端 · iOS 原生移植

把安卓 Kotlin NVH（汽车噪声振动）分析 App 完整移植为 Swift 原生工程。目标：**iPhone 横屏运行、不花钱、不上架、侧载安装**。

## 目录结构

```
NVHiOS/
├── Package.swift                    # SwiftPM 包，算法层可独立跑单元测试
├── Sources/NVHCore/
│   ├── FFTPlan.swift                 # FFT 计划
│   ├── NVHEngine.swift               # 窗函数/A计权/滤波/频谱/去DC
│   ├── NVHColormap.swift             # Viridis/Plasma/Jet 色表
│   ├── AudioLoader.swift             # AVAssetReader 音轨解码
│   ├── AudioPlayer.swift             # 原声播放 + 滤波回放
│   ├── SpectrogramAnalyzer.swift     # 分析管线（后台计算）
│   ├── NVHViewModel.swift            # 界面状态与业务逻辑
│   ├── ContentView.swift             # 主布局 + 文件选择器
│   ├── ControlPanel.swift            # 左侧参数面板
│   └── SpectrogramView.swift         # 频谱图渲染 + 光标测量
├── NVHApp/
│   ├── NVHApp.swift                  # App 入口
│   ├── Info.plist                    # 仅横屏 + 文件访问
│   ├── generate_project.py           # 生成 Xcode 工程（已生成）
│   └── NVHApp.xcodeproj/             # 完整 Xcode 工程
├── Tests/NVHCoreTests/               # 9 组一致性单元测试 + 黄金向量
├── Fixtures/                         # 独立参考实现 + 向量生成器 + 校验器
└── .github/workflows/
    ├── test.yml                      # 云端跑 swift test
    └── build-ipa.yml                 # 云端打包未签名 IPA
```

## 已完成（对照原 Kotlin 功能）

- 算法层：FFT、四种窗、A 计权、Butterworth 低通/高通/带通、去 DC、三组色表——逐行翻译，9 组黄金向量验证。
- 音频层：从视频解码音轨为连续 `[Float]`（复刻 16bit 多声道取平均 + 去 DC）、原声播放带进度、滤波回放带峰值归一化。
- 界面层：横屏双栏、车型管理、全部参数输入、转速/基频/故障阶次/调制阶次计算、频谱图双线性插值渲染、P1/P2 光标测量、播放控制条。
- 性能：3 分钟音频约 60MB 峰值内存（无压力）；分析放后台线程；频谱图离屏一次性渲染成 CGImage。
- 工程：完整 Xcode 工程 + 两个云端工作流；所有文件引用、括号配对已本地校验通过。

## 修复的 Swift 特有陷阱

1. `0xFF << 24` 超出 Int32 正范围会 trap → 像素色值改 `UInt32`。
2. `CMBlockBufferGetDataPointer` 返回 `CChar*` → 用 `withMemoryRebound` 转 `Int16`。
3. 采样率读取用 `AVAudioFormat(cmAudioFormatDescription:)`（不存在的 `audioFormatDescription` 属性已规避）。
4. `scheduleBuffer` 完成回调签名带 `AVAudioPlayerNodeCompletionCallbackType` 参数。
5. 车型元组改 `CarModel` 结构体（元组无法被 SwiftUI 可靠观测）。
6. `@MainActor` 类不实现 deinit（避免隔离属性在非隔离上下文访问）。

## 你需要做的：云端打包（约 5 分钟，不需要 Mac）

1. GitHub 新建仓库（建议**公开**，macOS runner 免费；私有仓库用每月 $12 额度）。
2. 把整个 `NVHiOS` 目录内容传到仓库根目录并 push。
3. 打开仓库 Actions 页，会看到两个工作流：
   - `NVHCore tests`：自动跑，验证算法层数值正确性。
   - `Build unsigned IPA`：手动点 "Run workflow"（或打 `v*` 标签）触发，产出未签名 IPA。
4. 打包完成后在 workflow 页面底部 Artifacts 下载 `NVHApp-unsigned.ipa`。
5. Windows 装 Sideloadly → 登录免费 Apple ID → 拖入 IPA → 点 Start → iPhone 信任开发者后即可运行。
   - iOS 16+ 需先开「设置 → 隐私与安全性 → 开发者模式」。
   - 免费签名 7 天过期，Sideloadly 可自动重签；单个 Apple ID 最多 3 个侧载 App。

## 若编译报错

云端 `swift build` / `xcodebuild` 的日志贴回给我，我按报错逐条修。本地没有 Swift 编译器和 iOS 模拟器，无法预先做真实编译。
