# 源码目录、模块边界与文件职责

| 状态 | 对应源码范围 | 创建日期 | 最后更新 |
| --- | --- | --- | --- |
| P1 应用与四个库采用的工程约束 | App、Packages/VistelKit、config、scripts、research | 2026-12-10 | 2026-12-31 |

<a id="purpose"></a>
## 一、组织原则与维护源

本主题细化[系统架构](20261210-system-design.md#modules)，规定代码放哪里、依赖谁、一个文件负责什么。采用“编译模块 → 业务能力 → 必要的职责分组”，避免仓库根部堆积 capture-manager、capture-service、capture-view 等平级文件夹，也避免所有模型或服务挤到全局 Models/Services 目录。

精确文件清单、目标允许的 import、目录容量上限由 [layout.json](../../config/quality/layout.json) 维护；本篇第四章由 `python3 scripts/check_quality.py --write-generated` 生成。生成清单中「【规划】」表示已登记职责但尚无对应源码文件。只在实现某个职责时创建目录与文件；真实需要变化时同步修改清单和本主题，不用相近名字绕过登记。

<a id="root-layout"></a>
## 二、仓库根目录与命名

[发行包检查](../../scripts/check_release.py)单独核验已签名和装订公证票据的本地应用。与双配置构建的区别见[实施与验证](../06-delivery/20261210-implementation-validation.md#gates)。

```text
Vistel/
├── App/                              # Xcode 应用与界面集成
│   ├── Vistel.xcodeproj/           # 工程文件、共享 scheme
│   ├── Configuration/                # xcconfig、Info.plist、entitlements
│   ├── Vistel/                    # 应用 Swift 源码和资源
│   └── Tests/                        # app 单元集成及 UI 测试
├── Packages/VistelKit/             # 一个本地 package，四个稳定边界 target
│   ├── Package.swift
│   ├── Sources/                      # Core、Application、Imaging、MacPlatform
│   └── Tests/                        # 与对应 target/domain 对齐
├── config/quality/                   # 结构及检查规则的机器权威
├── scripts/                          # 少量可直接运行的维护入口
│   └── quality/                      # 入口共享的配置、结构和工具执行实现
├── tools/SourceAudit/                # 本机 SwiftSyntax 检查器，不参与产品
├── research/probes/                  # 不参与产品的可丢弃 API 探针
└── docs/                             # 日期主题文档，规则另见维护制度
```

Swift 源码目录用 UpperCamelCase，名称是稳定业务/职责词；Swift 文件用主要类型的 UpperCamelCase.swift。代码树不使用日期或 kebab-case 命名；日期规则只用于普通文档。`App` 与 `Packages` 的层级来自构建工具，其余不为对称性补空层。

仓库根只放固定入口和工具需要的点配置；没有 Sources2、Common、Shared、Utils、Helpers、Managers、Misc 等兜底目录。跨业务复用 UI 放 `UI` 的明确子域；纯模型放 Core 对应域；若说不出归属，先判断职责再建文件。`System` 仅限 macOS 通用系统适配，不能放文档状态或图像算法。

<a id="layers"></a>
## 三、编译模块与依赖方向

```mermaid
flowchart TD
    App["VistelApp：组合与展示"] --> Application["VistelApplication：用例和 ports"]
    App --> Mac["VistelMacPlatform：Apple 系统适配"]
    App --> Imaging["VistelImaging：图像实现"]
    App --> Core["VistelCore：模型和纯规则"]
    Mac --> Imaging
    Mac --> Application
    Mac --> Core
    Imaging --> Application
    Imaging --> Core
    Application --> Core
```

| 编译模块 | 可以做 | 不允许做 |
| --- | --- | --- |
| VistelCore | Foundation 值模型、单位、错误、校验和纯几何 | AppKit/SwiftUI/ScreenCaptureKit、文件 IO、全局状态和系统权限 |
| VistelApplication | 文档 actor、可测试用例、事务、滚动状态机、所需能力协议 | SDK 对象、具体文件实现、NSWindow、具体图像算法、向下直接构造平台对象 |
| VistelImaging | Core Graphics、Core Text 像素处理，Accelerate 负责分块通道转换，执行 Application 的 raster port | UI、权限、AX、热键、直接写恢复文件 |
| VistelMacPlatform | 捕获、AX、Live Text、系统事件、磁盘和剪贴板；实现 ports | 导入 app、维护全局文档真相、定义重复业务状态机 |
| VistelApp | CompositionRoot 装配、UI 状态与模式、窗口生命周期、SDK view host | 实现拼接/编码算法或恢复文件格式；从 View 直接访问 AX/磁盘 |

App 是唯一依赖装配点，默认显式 initializer 注入。Application 定义它需要的协议，Imaging/MacPlatform 实现，禁止将所有依赖都经由 AppEnvironment 到处查找。AppEnvironment 只给应用/窗口装配使用，叶子视图得到窄参数或动作，不接收全套服务。

Core 和 Application 的 snapshot/token/lease 是 Sendable 值描述；CGImage、CVPixelBuffer、NSImage、NSWindow、AXUIElement、ImageAnalysis 等 Apple 对象留在 Imaging/Platform/UI 的明确适配边界。LiveTextController 属于 MacPlatform 的 MainActor 接口，OCRCoordinator 是 app 的用户模式协调器；不在 Application 中虚构跨平台 overlay 协议。WindowCoordinator 是 app 窗口所有者，DocumentStore 属于 Application，ImagePipeline 属于 Imaging；这三个名称不能都演变成平台层的 Manager。

同一 app target 内的 Features 不直接读取另一个 Feature 的私有 controller/state。共享编辑能力经 UI/Canvas 和 Application ports 协作；切换窗口由 Coordination 调度。Swift 目录本身不提供模块隔离：target 依赖由 Package/Xcode 建立，import allowlist 与真实 target 图需共同核验，仍不能代替评审隐式重导出和业务越层。

<a id="file-map"></a>
## 四、各目录的精确文件划分

以下为清单生成区。每个文件的说明是责任边界，不要求在文件里强行声明同名 class；纯值类型与紧密相关的短 enum 可以合放，规则见编码规范。增加 API 仍须遵循[契约权威](../03-contracts/20261210-domain-contracts.md#authority)，本表不复制其字段。

<!-- layout:start -->
### 4.1 VistelApp

`App/Vistel/`

```text
├── Composition/
│   ├── VistelApp.swift  # 唯一应用入口
│   ├── AppDelegate.swift  # 系统应用回调
│   ├── CompositionRoot.swift  # 构造并注入依赖
│   └── AppEnvironment.swift  # 【规划】限定应用级依赖的不可变容器
├── Shell/
│   ├── StatusItemController.swift  # 菜单栏项生命周期
│   ├── MainMenuBuilder.swift  # 菜单动作声明
│   └── HotkeyRouter.swift  # 注册动作到会话入口的路由
├── Coordination/
│   ├── SessionCoordinator.swift  # 采集状态及 generation
│   ├── WindowCoordinator.swift  # 窗口创建交接及关闭
│   ├── WindowRegistry.swift  # 按所有者登记窗口
│   ├── DocumentWindowFactory.swift  # 编辑或贴图窗口装配
│   ├── SessionCleanupBag.swift  # 会话任务观察者清理令牌
│   └── QuickCaptureSession.swift  # 就地截图文档、滚动与取消交接
├── Features/
│   ├── Capture/
│   │   ├── CaptureController.swift  # 框选交互与用例调用
│   │   ├── CaptureViewState.swift  # 界面可观察状态
│   │   ├── SelectionOverlayWindow.swift  # 单屏选择蒙层
│   │   ├── SelectionContentView.swift  # 选择画布组合
│   │   ├── DimensionBadgeView.swift  # 附属尺寸标签
│   │   ├── MagnifierView.swift  # 框选放大镜
│   │   ├── QuickSelectionView.swift  # 吸附框选与冻结画面绘制
│   │   └── SelectionGesture.swift  # 选区位移与八向缩放
│   ├── Editor/
│   │   ├── EditorController.swift  # 文档动作与模式转换
│   │   ├── EditorViewState.swift  # 界面快照
│   │   ├── EditorWindow.swift  # 编辑窗口外壳
│   │   ├── EditorContentView.swift  # 工具栏与画布装配
│   │   └── InlineEditor.swift  # 就地编辑的事件优先级与浮栏定位
│   ├── Pin/
│   │   ├── PinController.swift  # 【规划】贴图展示与用户动作
│   │   ├── PinWindow.swift  # 置顶拖动及窗口外壳
│   │   ├── PinContentView.swift  # 【规划】复用编辑画布
│   │   ├── PinContextMenu.swift  # 贴图菜单
│   │   └── PinActionsView.swift  # 贴图悬浮操作与缩放手柄
│   ├── Scroll/
│   │   ├── ScrollController.swift  # 滚动会话 UI 控制
│   │   ├── ScrollViewState.swift  # 预览进度与错误显示
│   │   ├── ScrollControlsPanel.swift  # 长图面板高度、选区避让与暂停继续、完成、取消控件
│   │   ├── ScrollInteraction.swift  # 目标窗口交接与手动滚动识别
│   │   └── ScrollPreviewView.swift  # 等比缩略预览、短图居中与长图滚动跟随
│   ├── OCR/
│   │   ├── OCRCoordinator.swift  # 文档模式及识别版本核验
│   │   ├── OCRLineSelection.swift  # 分块文字的整图锚点、字符选区与高亮
│   │   ├── OCRViewState.swift  # 识别进度与选区状态
│   │   └── TextSelectionCommands.swift  # 选字键盘与复制动作
│   ├── Settings/
│   │   ├── SettingsController.swift  # 设置读取验证与提交
│   │   ├── SettingsWindowController.swift  # 设置窗口归属
│   │   ├── SettingsView.swift  # 设置分组、开关与权限布局
│   │   ├── CaptureSettingsView.swift  # 【规划】截图参数
│   │   ├── PinSettingsView.swift  # 【规划】恢复和贴图设置
│   │   ├── PermissionsView.swift  # 【规划】权限状态和入口
│   │   └── HotkeySettingsView.swift  # 【规划】快捷键设置
│   └── Home/
│       ├── MainPanelController.swift  # 主面板展示及入口
│       ├── MainPanelView.swift  # 主面板布局、启动按钮和显示器选择
│       └── GuidePanel.swift  # 操作指南与关于窗口
└── UI/
    ├── Canvas/
    │   ├── CanvasView.swift  # 画布视图和绘制调度
    │   ├── CanvasTransform.swift  # 源像素到视图变换
    │   ├── ImageViewport.swift  # 长图与贴图的匹配尺寸、锚点缩放和拖移
    │   ├── CanvasEventRouter.swift  # 分派当前模式输入
    │   ├── AnnotationHitTester.swift  # 对象命中
    │   ├── SelectionHandlesView.swift  # 编辑控制柄
    │   └── Interactions/
    │       ├── ShapeInteraction.swift  # 矩形椭圆直线箭头手势
    │       ├── PenInteraction.swift  # 笔画采样
    │       ├── TextInteraction.swift  # 文字输入与提交
    │       ├── CropInteraction.swift  # 裁剪框预览和确认
    │       └── SelectionInteraction.swift  # 对象移动缩放
    ├── Toolbar/
    │   ├── EditorToolbarView.swift  # 工具栏组合
    │   ├── ToolbarHints.swift  # 工具栏与参数提示的命中、时序和定位
    │   ├── ToolbarAction.swift  # 有类型的动作集合
    │   ├── ToolbarViewState.swift  # 选中禁用状态
    │   ├── ToolbarItemFactory.swift  # 【规划】按钮样式与动作绑定
    │   ├── ToolOptionsView.swift  # 当前工具参数
    │   └── FloatingToolbarLayout.swift  # 悬浮栏分组与紧凑命令布局
    └── Components/
        ├── IconButton.swift  # 可访问的图标按钮
        ├── InlineHintView.swift  # 窗口内提示气泡、指向箭头与快捷键绘制
        ├── ColorWell.swift  # 【规划】颜色参数控件
        ├── ShortcutRecorder.swift  # 局部快捷键录入
        └── DesignTheme.swift  # Vistel 视觉参数、毛玻璃背景和本地图标
```

### 4.2 VistelCore

`Packages/VistelKit/Sources/VistelCore/`

```text
├── VistelError.swift  # 跨模块错误值
├── Limits.swift  # 资源限制值及验证
├── Identity/
│   ├── SessionIdentity.swift  # SessionID 和 generation
│   └── DocumentIdentity.swift  # 文档标注贴图动作的强类型 ID
├── Geometry/
│   ├── PixelGeometry.swift  # 像素坐标与矩形
│   ├── ScreenGeometry.swift  # 逻辑屏幕坐标值
│   └── CoordinateMapping.swift  # 【规划】不依赖 SDK 的坐标变换
├── Raster/
│   ├── RasterIdentity.swift  # RasterID 与 LeaseID
│   ├── RasterLease.swift  # 不可变租约描述及尺寸
│   └── EncodedImageLease.swift  # 预算内编码数据及其所有权
├── Capture/
│   ├── CaptureModels.swift  # 模式请求选择和枚举值
│   └── CaptureSpace.swift  # 显示器捕获空间及 epoch
├── Documents/
│   ├── DocumentSnapshot.swift  # 不可变文档快照
│   ├── Annotation.swift  # 标注及几何枚举
│   ├── AnnotationStyle.swift  # 描边文字马赛克参数
│   ├── EditTransaction.swift  # 编辑命令值与校验
│   └── Viewport.swift  # 视口和贴图显示状态
├── Scroll/
│   ├── ScrollModels.swift  # 请求状态暂停与停止原因
│   ├── StitchModels.swift  # 候选结果及进度
│   └── ScrollTarget.swift  # 不含 AX 对象的滚动目标
├── TextRecognition/
│   └── OCRModels.swift  # 识别输入状态与版本键
└── Preferences/
    ├── Settings.swift  # 设置及默认值
    └── RecoveryManifest.swift  # 版本化清单及 blob 引用
```

### 4.3 VistelApplication

`Packages/VistelKit/Sources/VistelApplication/`

```text
├── Documents/
│   ├── DocumentStore.swift  # 文档 actor 及版本提交
│   ├── CommandHistory.swift  # 可逆编辑和历史
│   └── DocumentValidator.swift  # 命令整体合法性
├── Export/
│   ├── ExportService.swift  # 渲染与输出事务
│   └── ExportModels.swift  # 请求和回执
├── Scroll/
│   ├── ScrollSession.swift  # 无界面采集状态机
│   ├── ScrollPipeline.swift  # 帧与候选租约交接及已提交结果转交文档
│   ├── ScrollScheduler.swift  # 单个在途动作及取消
│   ├── ScrollLiveInput.swift  # 目标绑定、首帧与单批次观察消费
│   ├── ScrollVerification.swift  # 投递后稳定观察与独立验证帧
│   └── ScrollTerminationPolicy.swift  # 到底证据与时限
├── Recovery/
│   ├── RecoveryService.swift  # 设置驱动的快照恢复流程
│   └── RecoverySnapshotBuilder.swift  # 从当前贴图形成恢复输入
└── Ports/
    ├── CapturePort.swift  # 静态帧及流能力接口
    ├── RasterPort.swift  # 渲染导入与租约接口
    ├── ScrollPort.swift  # 目标解析与投递接口
    ├── OutputPort.swift  # 剪贴板及文件输出接口
    ├── PersistencePort.swift  # 设置与恢复读写接口
    ├── Clock.swift  # 可替换单调时钟
    ├── StitchPort.swift  # 候选提议提交放弃与最终图像租约接口
    └── ImageCodecPort.swift  # 统一图像编解码及编码数据预算接口
```

### 4.4 VistelImaging

`Packages/VistelKit/Sources/VistelImaging/`

```text
├── Raster/
│   ├── ImagePipeline.swift  # 像素仓库 actor 和任务入口
│   ├── ClosedLeaseOwners.swift  # 已关闭租约所有者的失效检查和回收
│   ├── RasterStorage.swift  # 不可变缓冲及租约引用
│   └── RasterBudget.swift  # 分配预留和总预算
├── Rendering/
│   ├── DocumentRenderer.swift  # 统一渲染顺序
│   ├── AnnotationRenderer.swift  # 形状画笔绘制
│   ├── TextRenderer.swift  # Core Text 布局绘制
│   └── MosaicRenderer.swift  # 底图像素化处理
├── Stitching/
│   ├── Matching/
│   │   ├── FrameFingerprint.swift  # 缩略图特征
│   │   ├── LocalMotionMask.swift  # 局部动态块识别
│   │   ├── VerticalAlignment.swift  # 位移候选与一致性
│   │   ├── MirrorAlignment.swift  # 投屏压缩帧的亮度匹配、位移与歧义校验
│   │   └── FixedRegionDetector.swift  # 固定头尾证据
│   └── Composition/
│       ├── StitchEngine.swift  # 候选提议和原子提交
│       ├── StitchCanvas.swift  # 累计图像和头尾合成
│       └── StitchPreviewRenderer.swift  # 受限缩略预览
└── Codecs/
    └── ImageCodec.swift  # ImageIO 编解码唯一实现与尺寸验证
```

### 4.5 VistelMacPlatform

`Packages/VistelKit/Sources/VistelMacPlatform/`

```text
├── Capture/
│   ├── ScreenCaptureService.swift  # 冻结单帧、像素流、epoch owner 与停止回收适配
│   ├── ScreenStreamSource.swift  # 采集批次、最新帧缓冲及租约交接
│   ├── ScreenStreamDriver.swift  # SCStream 启停、回调排空与只读像素桥接
│   ├── DisplayCatalog.swift  # 显示器枚举与 epoch
│   ├── WindowCatalog.swift  # 窗口枚举和有效性
│   ├── ScreenCoordinateMapper.swift  # AppKit 与系统坐标桥接
│   └── CaptureFrameAdapter.swift  # 系统像素到规范 raster
├── Scroll/
│   ├── ScrollTargetResolver.swift  # AX 及窗口目标定位
│   ├── AXScrollDriver.swift  # 可验证 AX 动作
│   ├── DirectedScrollDriver.swift  # 定向滚动事件
│   ├── ScrcpyWindow.swift  # 无应用标识的投屏窗口识别与被动采集校验
│   ├── ChromeWheelDriver.swift  # 显式启用的 Chrome 网页锚点与系统滚轮投递
│   └── ForegroundTargetValidator.swift  # 投递前检查目标
├── TextRecognition/
│   ├── TiledTextRecognizer.swift  # Vision 分块识别及行和字符定位
│   ├── VisionBuffer.swift  # Vision 分块与放大复核的 BGRA 缓冲预留和填充
│   ├── HorizontalTextJoin.swift  # 横向相邻识别块的跨界行匹配与字符位置合并
│   ├── MixedTextReview.swift  # 小图中英混排行的空间匹配与单字复核
│   ├── ImageAnalysisQueue.swift  # 共享分析器队列
│   ├── LiveTextController.swift  # SDK overlay 绑定选择和清理
│   └── LiveTextImageAdapter.swift  # 图像及内容坐标适配
├── System/
│   ├── PermissionService.swift  # 只读授权检查和显式请求
│   ├── SystemSettingsOpener.swift  # 打开系统设置
│   ├── HotkeyService.swift  # 有限系统热键注册
│   ├── ClipboardWriter.swift  # 图片文字剪贴板
│   ├── ClipboardReader.swift  # 读取受限图片数据并交给统一 decoder
│   ├── FileImageWriter.swift  # 用户导出文件的原子字节写入，路径与恢复区域隔离
│   └── Lifecycle/
│       ├── ApplicationInstanceLock.swift  # 同一用户会话的独立进程锁
│       ├── DisplayChangeObserver.swift  # 【规划】显示器变化取消信号
│       └── WorkspaceStateObserver.swift  # 锁屏和空间变化信号
└── Persistence/
    ├── JSONSettingsStore.swift  # 设置编码读取
    ├── PinRecoveryStore.swift  # 设置恢复写入清理的唯一串行 actor
    ├── RecoveryManifestCodec.swift  # schema 验证
    ├── BlobStore.swift  # 仅由 PinRecoveryStore 使用的同步 blob helper
    ├── AtomicFileWriter.swift  # 无状态同步 helper，由各自路径 owner 在隔离上下文调用
    └── ApplicationDataPaths.swift  # 仅应用自有路径
```

### 4.6 SourceAudit 工程工具

`tools/SourceAudit/`

```text
├── AuditModels.swift  # 语法审计请求和结果值
├── SourceAuditor.swift  # 全条件分支 AST 与注释审计
└── SourceAuditCommand.swift  # stdin/stdout JSON 命令入口
```
<!-- layout:end -->

<a id="tests"></a>
## 五、测试目录与场景文件

Package 测试根固定为 `Packages/VistelKit/Tests/<TargetName>Tests/`，仅在其下创建与被测业务域一致的子目录。例：Core 的 `Geometry/CoordinateMappingTests.swift`，Application 的 `Documents/DocumentStoreTests.swift`，Imaging 的 `Stitching/VerticalAlignmentTests.swift`，MacPlatform 的 `Capture/ScreenCoordinateMapperTests.swift`。测试按被验证的能力命名，不给每个 private helper 建镜像测试文件。

`App/Tests/VistelAppTests/` 按 Capture、Editor、Pin、Scroll、OCR 等业务域放 controller/窗口集成测试；`App/Tests/VistelUITests/Flows/` 放 CaptureEditPinFlowTests、OCRSelectionFlowTests、ScrollCaptureFlowTests，`Lifecycle/` 放 OverlayCleanupTests。测试输入按对应 target 的 `Fixtures/<Domain>/` 管理，合成图生成器放该 target 的 `Support/`，不出现项目级万能 TestUtils。

Fake 以能力命名，如 FakeCapturePort、FailingClipboardWriter；只服务一个场景时与测试同文件，跨文件使用再放该 target 的 `Support/`。测试依赖只增加 XCTest/Testing 及对应生产模块可见的下层依赖；UI test 可导入测试框架，禁止通过测试扩大生产 target 的依赖。真机与权限测试单独标记，不将无法运行当作通过。

<a id="non-source"></a>
## 六、资源、配置和脚本文件

| 目录 | 文件及用途 | 约束 |
| --- | --- | --- |
| App/Vistel.xcodeproj | project.pbxproj；xcshareddata/xcschemes/Vistel.xcscheme | 共享 scheme 可入库；用户状态忽略；target 文件归属需与本清单一致 |
| App/Configuration | Base.xcconfig 保存共享配置与本机 Release 验证标识 | 分配置设置在工程内，Info.plist 由 Xcode 生成。独立分配置文件和 entitlements 尚未采用，不存个人 Team 或证书私钥 |
| App/Resources | Lucide.json、Lucide-LICENSE.txt | 随包分发的功能图标路径与许可，来源为 design/assets |
| App/Resources | AppIcon.icon、VistelArtwork.png、Assets.xcassets/VistelStatus.imageset | 系统图标与面板插图分别对应 design/Vistel/Glass/B-Float 下的 Vistel.icon 和 macOS/Default.png。菜单栏使用 design/assets/VistelStatus.svg 的 18 点单色模板 |
| App/Vistel/Resources | 规划中的 Localizable.xcstrings | 存放本地化文案，不存业务代码 |
| Packages/VistelKit | Package.swift；Package.resolved 仅有实际解析依赖时出现 | 声明四 target 及本章 DAG；不为每个 feature 再造 package |
| config/quality | layout.json（路径/import/SDK 白名单）；policy.json（工具版本/门槛）；exceptions.json（窄例外） | 不用于应用运行配置；修改后生成并核验派生配置/文档 |
| scripts | check_docs.py；check_quality.py；bootstrap_quality.py；run_sdk_probe.py | 保持少量命令入口，参数解析不承载业务算法 |
| scripts/quality | configuration.py、evidence.py、repository.py、runner.py | 规则派生、输入指纹、Git/评审可见性与流程编排，入口不承载检查算法 |
| scripts/quality/structure | schema.py、layout.py | 清单类型/容量/命名、真实文件归属和依赖规则 |
| scripts/quality/swift | audit.py、tools.py | SwiftSyntax helper 构建、窄例外、固定版格式/lint |
| scripts/quality/build | package_graph.py、xcode_graph.py、production.py、release.py | target 图、文件成员、有效配置、构建测试和开发诊断参数隔离检查 |
| scripts/quality/tests | test_layout.py、test_catalog.py、test_safety.py、test_build_graph.py、test_evidence.py、test_repository.py、test_swift_rules.py | 语法/结构/构建负例与证据版本回归，均不模拟应用验收 |
| tools/SourceAudit | AuditModels.swift、SourceAuditor.swift、SourceAuditCommand.swift | 使用当前 Xcode 的 SwiftParser/SwiftSyntax，解析全部条件分支，不引入 app 运行时依赖 |
| research/probes | `AppleSDKProbe.swift` 核对 SDK 签名。`CaptureProbe.swift` 管理 P0-01 入口、显示器与权限状态；`CaptureFixture.swift` 在独立进程绘制测试色块；`CaptureProbeRun.swift` 执行采集对照；`CaptureProbePixels.swift` 核对采集尺寸和采样点 | 仅用于研究，不加入生产 target。转生产前按真实责任拆分并重验 |
| research/probes | `FocusProbe.swift` 管理 P0-02 的目标交接、首帧和暂停；`FocusProbeWindows.swift` 创建控制条、穿透蒙层和滚动样例；`FocusProbeInput.swift` 核对目标及定向输入；`FocusProbeDesktopTrial.swift` 使用自造窗口验证桌面输入与焦点切换 | 仅用于研究；桌面集成测试使用独立入口，点击和滚轮先核对自有窗口 |
| research/probes | `ScrollEvidenceOutput.swift` 分类并记录真实帧流；`ScrollEvidenceProbe.swift` 管理 P0-03 自造目标和流生命周期；`ScrollEvidenceVerification.swift` 核对投递、稳定等待、独立帧和到底证据 | 仅用于研究；原始帧保存在本机忽略目录 |
| research/probes | `LiveTextEvidenceFixture.swift` 生成自造长图；`LiveTextEvidenceCanvas.swift` 验证可见绘制、坐标与边缘滚动；`LiveTextEvidenceProbe.swift` 检查选字和复制；`LiveTextEvidenceGesture.swift` 在独立测试窗口执行连续拖选 | 仅用于研究；复制使用独立测试剪贴板 |
| research/probes | `LiveTextEvidenceTiledOCR.swift` 将重叠识别分块映射到原图；`LiveTextEvidenceSelection.swift` 承载整图字符选区和行框 | P0-04 长图替代路线实验 |
| research/probes | `ChromeEvidenceProbe.swift` 验证实际 Chrome 原生滚动驱动；`ChromeEvidenceWindow.swift` 检查窗口归属、滚轮目标和采集帧；`run_chrome_evidence.py` 和 `chrome-evidence-fixture.html` 提供隔离配置及仅本机可见的自造虚拟列表 | P0-05 研究实验，不接入应用 target |
| 根工具配置 | .editorconfig、.swift-format、.swiftlint.yml、.gitignore | 工具固定路径例外；规则来源与版本见编码规范 |

构建产物在 .build、DerivedData、build、dist 或 local-results，禁止放 Sources。图片 fixture 归测试，截图原始证据归对应文档主题 assets 或本地忽略的 private 目录；不创建横跨所有用途的根 assets。

<a id="growth"></a>
## 七、增长、拆分与检查

默认叶目录超过 8 个 Swift 文件或直接子目录超过 8 个时发出整理警告，超过 12 个阻断；目标根下相对目录深度最多 4 层。当前清单各叶目录均在警戒值内。这些是容量门槛而不是“每满 8 个就机械加一层”：优先按数据所有权或变化原因分组，例如 Stitching/Matching 与 Stitching/Composition。

禁止 `Part1/Part2`、`FeatureA/FeatureB`、名称带 Final/New/V2 的普通代码目录，以及只包一个同名文件的装饰目录。单个 cohesive 文件小于门槛时留在所属域，不为 Model/View/Service 各造只含一文件的目录。预期长期存在且有构建工具原因的 Sources、Resources 等包装层除外。

新增文件先判断能否落入已有职责；需要独立责任时更新 layout.json 的文件说明。新增子域要说明边界、输入输出与依赖，不先把东西放 Utils。重命名同步类型引用、target membership、测试及文档；不建立转发别名维持内部旧名。check_quality 检查清单 schema/容量/拼写、所有分支 import、已出现文件的归属与目录容量，屏蔽和危险模式经 SwiftSyntax 检查。排除仅匹配仓库根声明的 artifact path，不按任意路径分量忽略 build/dist；artifact path 不得与源码根重叠。非 Swift 产品源码一律拒绝，不能借 .m/.metal 绕过。

实际存在 Package.swift 时，用 dump-package 核对四 target 的依赖、源路径、显式 sources/exclude 与隔离设置；Xcode 使用显式 PBXGroup/FileReference 的 source membership，暂不采用自动同步组，工具会拒绝不支持的配置而不静默跳过。local package 必须指向本仓库 VistelKit，不允许额外远端依赖。构建检查还核对 Debug/Release 的有效设置。

设计模式不要求所有计划文件存在；P1 起 --require-production 要求最小应用/四模块/测试/scheme，并实际运行 swift test、Debug build-for-testing、Release build、双配置产物检查和 Debug AppTests 的 test-without-building。单个占位 Swift 文件不能通过，UI 功能验收仍由实施矩阵完成。

<a id="update-log"></a>
## 八、更新记录

| 日期 | 变更摘要 | 关联模块 / 说明 |
| --- | --- | --- |
| 2026-12-31 | 登记 scrcpy 窗口识别与投屏画面匹配职责 | VistelMacPlatform、VistelImaging |
| 2026-12-30 | 登记就地长图、贴图共用的 ImageViewport | App/Vistel/UI/Canvas |
| 2026-12-30 | 补充长图面板与预览视图的布局、滚动职责 | App/Vistel/Features/Scroll |
| 2026-12-30 | 登记工具栏提示的定位和气泡绘制职责 | App/Vistel/UI |
| 2026-12-30 | 登记 B 原稿与状态栏模板的资源位置 | App/Resources |
| 2026-12-30 | 登记面板、贴图悬浮操作、设计组件与图标资源 | App/Vistel、App/Resources |
| 2026-12-30 | 区分规划与现有文件，说明发行包检查入口 | 工程检查 |
| 2026-12-30 | 区分现有配置和规划资源，补双配置构建检查 | App、scripts/quality/build |
| 2026-12-30 | 登记跨列文字合并与 Vision 缓冲职责 | VistelMacPlatform/TextRecognition |
| 2026-12-30 | 登记租约所有者关闭记录的维护职责 | VistelImaging/Raster |
| 2026-12-30 | 登记小图混排逐行复核职责 | VistelMacPlatform/TextRecognition |
| 2026-12-29 | 登记目标交接、手动接管和预览控件职责 | Features/Scroll |
| 2026-12-29 | 在图像模块登记系统 Accelerate，用于转换就地 OCR 的输入像素 | VistelImaging/Raster |
| 2026-12-26 | 登记 Chrome 兼容模式的网页命中与滚轮投递 | VistelMacPlatform/Scroll |
| 2026-12-21 | 在 MacPlatform 登记 Vision 分块识别与字符定位 | P4-01 |
| 2026-12-10 | 补齐五个模块及域内文件责任、测试资源和目录增长规范；登记 P0-01 采集和 P0-02 焦点探针 | 系统架构；layout.json；research/probes |
