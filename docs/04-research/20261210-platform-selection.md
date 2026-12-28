# 原生平台、采集与交互技术选择

| 状态 | 对应源码范围 | 创建日期 | 最后更新 |
| --- | --- | --- | --- |
| 平台选择与实现依据，验收见实施清单 | 新应用与 research/probes；旧工程仅作来源研究 | 2026-12-10 | 2026-12-28 |

<a id="context"></a>
## 一、决策问题与约束

本项目是个人桌面截图工具，核心难点是屏幕、窗口坐标、原生浮层生命周期、图像编辑和跨应用滚动。用户已选择独立重写而且每次只截一屏；本轮不要求跨平台、网页入口、账号或云服务。研究需为这些边界选择可维护的技术，而非重复旧宿主注入路线。

证据包括当前会话、旧自有工程基线、Apple 官方公开文档与本机 SDK 编译探针。查阅日期为 2026-12-10。本文的比较是本项目的设计判断，未进行不同框架的耗时或内存基准。

<a id="selection"></a>
## 二、候选、建议与代价

### 2.1 桌面框架

| 候选 | 对本项目的适配判断 | 采用情况 |
| --- | --- | --- |
| Swift + AppKit | 可直接管理 NSWindow、绘制、输入、菜单和系统坐标；需要编写 Canvas 与完整标注，无法沿用旧宿主编辑器 | 已采用，设置窗口也使用 AppKit |
| 全 SwiftUI | 设置、表单便于维护；精确 Canvas、光标、非激活浮窗仍需要 AppKit 桥接 | 不作为编辑画布唯一框架，避免双重状态所有权 |
| Qt | 旧项目有经验，但仍要写 macOS 权限/采集/选字适配；新项目不需要其跨平台收益 | 不引入；旧 QtBridge 与 Launcher 不作为依赖 |
| Electron/Tauri | 可用网页 Canvas，但截图、置顶、AX 和 Live Text 仍需原生适配与状态桥接 | 当前不采用；没有基准证明其不够快，决定基于接入边界 |

### 2.2 采集与滚动

采用 ScreenCaptureKit 的公开 API。静态截图使用 SCScreenshotManager，长截图用 SCStream 与受限队列；不用过时截图链作为默默降级路径。官方类文档列出过滤器和配置驱动的单帧捕获能力；本机探针实际 type-check 了对应调用。[Apple SCScreenshotManager](https://developer.apple.com/documentation/screencapturekit/scscreenshotmanager)

建议起始部署目标为 Apple Silicon/macOS 14.4+。单帧 API 的公开可用性早于此目标；选择 14.4 是初版收窄支持矩阵的建议，并非声称 Apple API 必须 14.4。Intel、旧系统与不同系统大版本必须有真机验收后才纳入承诺；SDK 能编译不能代替运行兼容。

默认自动滚动采用 AX 定位/动作及定向 CGEvent，手动模式只采像素。系统提供辅助功能信任状态检查和向特定 pid 发送事件的接口，但它们并不保证飞书/浏览器一定接受滚动；这部分由风险验证决定可用驱动与回退。[AXIsProcessTrusted](https://developer.apple.com/documentation/applicationservices/1460720-axisprocesstrusted)、[CGEvent](https://developer.apple.com/documentation/coregraphics/cgevent)

Chrome 159 的[定向滚轮复验](../06-delivery/20261210-implementation-validation.md#p7-chrome-delivery)显示，投递成功后页面仍可能收不到事件。因此保留默认手动回退，另提供用户单次启用的[系统滚轮选项](../02-domains/20261210-scroll-capture.md#target)。系统滚轮无法指定接收进程，切窗时仍有误投风险，不作为默认驱动。

配置的像素尺寸由 filter.contentRect 的 point 尺寸乘 pointPixelScale 后向上取整；不直接把 SCDisplay.width 当像素。过滤器排除整个应用，避免后创建的控制窗被采入。Apple 文档分别定义了 [pointPixelScale](https://developer.apple.com/documentation/screencapturekit/sccontentfilter/pointpixelscale) 与 [SCDisplay.width 的 point 单位](https://developer.apple.com/documentation/screencapturekit/scdisplay/width)。[SCFrameStatus.idle](https://developer.apple.com/documentation/screencapturekit/scframestatus/idle) 表示画面未变而无新帧，不单独证明到底；独立单帧验证的运行证据见[帧流实验](../06-delivery/20261210-implementation-validation.md#p0-03-evidence)及[停止策略](../06-delivery/20261210-implementation-validation.md#p5-05-evidence)。

### 2.3 OCR 与选字

短图优先 VisionKit ImageAnalyzer + ImageAnalysisOverlayView。官方提供 NSImageView 绑定和自定义内容矩形 delegate 两种接入点，本项目选 Canvas + contentsRect delegate，P0 已在长画布内的短图对照上验证映射。 [Apple Live Text 接入指南](https://developer.apple.com/documentation/visionkit/enabling-live-text-interactions-with-images) · [P0-04 实测](../06-delivery/20261210-implementation-validation.md#p0-04-evidence)

长图采用 Vision 分块识别和自绘连续选择层。P0-04 实测两张自造长图的整图 VisionKit 无结果，Vision 分块可在原图坐标持续选字与复制。识别范围及字符边界限制见[长图回归](../06-delivery/20261210-implementation-validation.md#p4-05-evidence)。 [OCR 机制](../02-domains/20261210-text-selection.md#long-image)

### 2.4 渲染、存储与构建

首版 Core Graphics/Core Text 处理有上限的连续 raster，统一 sRGB 与非破坏性文档；无 Metal 依赖。原图与输出仍为连续 raster；Canvas 只请求可见区域的 CPU 展示 tile，不依赖整张长图 layer 或 Metal。此展示策略不扩大原图的像素/内存上限。未来原图分块存储仍需重评，不预留无限尺寸承诺。

设置和可选恢复用版本化 JSON+PNG blob，串行原子写入；不引入数据库、服务端或私有文件格式。Xcode app target + 本地 Swift package 支持系统签名和纯逻辑测试；显式关闭默认 MainActor/Approachable Concurrency 及 NonisolatedNonsendingByDefault，具体固定项以编码规范为权威，并按 [Apple build settings](https://developer.apple.com/documentation/xcode/build-settings-reference)核对真实工程；首版无外部运行时依赖，采用系统框架。SF Symbols 的使用需在发布前确认所选符号可用性和资源许可；自有源码采用何种分发许可尚待用户决定。

### 2.5 签名与分发

建议 Developer ID 直接分发与公证，不再使用“每次构建就覆盖正式应用并临时签名”的维护方式。Apple 说明 macOS 会以 designated requirement 识别对受保护资源的访问，同一 bundle ID 本身不等于稳定身份。最终团队与 bundle ID 必须在首次正式安装前固定；证书和凭据不入库。[Apple 分发签名](https://developer.apple.com/documentation/xcode/creating-distribution-signed-code-for-the-mac/)

每台新电脑仍需本人授予屏幕采集/辅助功能，独立应用不继承 Snipaste 的激活或 TCC 权限。免费本地开发签名可供开发，但不能据此承诺对外分发不再触发授权。

<a id="reuse"></a>
## 三、旧项目自有代码的复用审计

来源基线：相邻 `SnipasteEnhanced` 仓库 commit `5eb2e49dd3fcb349b776684954f40bdbcb42a01e`，本轮检查工作树干净。新项目不以该仓库作为构建依赖。[候选文件指纹](assets/reuse-manifest.json) 记录位置、SHA256 与行数，本轮没有复制生产源文件。

| 来源 | 可保留知识/代码候选 | 必须重做的部分 |
| --- | --- | --- |
| native/ScrollStitcher.swift | 自写灰度/像素重叠、候选拒绝、固定头尾、测试样例 | 从全图持有模型适配 lease/预算/事务，验证重复列表和动态页 |
| native/FeatureBridge.swift | 自写图像指纹、局部运动判断、OCR 会话思路 | C ABI 与宿主耦合拆除，按新生命周期与类型重构 |
| tests/ScrollStitcherTests.swift、FrameStabilityTests.swift | 合成图、错位拒绝等回归输入与断言 | 先核对来源，再迁移到新模块；不继承测试通过状态 |
| CropOverlay、QtBridge、TrayTooltipGuard | 裁剪几何与历史问题可作研究材料 | Qt UI、原宿主 ABI、原工具栏、原生 tooltip 假设均不作为新实现 |
| Launcher 与旧构建/安装脚本 | 历史限制说明 | 不复用双进程启动/宿主重签名流程 |

旧版本 tooltip 的问题说明了跨框架测试的盲区：只验证 Qt 控件不能证明 AppKit 原生提示已经清理。新设计采用显式窗口登记和视图内提示，仍需真实菜单 tracking、失焦和显示器变化验证；不把旧问题简单归因于 Snipaste 本身。

<a id="evidence"></a>
## 四、本轮核验及其边界

[编译探针](../../research/probes/AppleSDKProbe.swift) 无入口，不运行。通过 `python3 scripts/run_sdk_probe.py --record` 记录 [原始结果](assets/sdk-probe-result.json)：Xcode 27.2 / Swift 6.4.2，host macOS 27.2.1，`arm64-apple-macos14.4`，Swift 6 strict concurrency、default-isolation nonisolated、关闭 NonisolatedNonsendingByDefault 的 type-check 返回 0。核验内容为 SCScreenshotManager、SCStream/idle、像素比例及应用级排除、Live Text contentsRect delegate/文本选择与隐藏附加按钮、AX 检查、定向滚动和热键注册 API 签名。

本轮没有调用这些函数、采集屏幕、发送滚动、改权限或启动新应用。部署目标 type-check 不代表在 macOS 14.4 真机通过。未完成的实际交互、画质、动态页面和签名更新验证列在 [实施与验证](../06-delivery/20261210-implementation-validation.md#gates)。

<a id="review"></a>
## 五、重评条件

出现必须支持 Windows/Intel/更旧系统、长图 OCR 不能满足跨行要求、目标客户端不接受定向输入、连续缓冲内存超限，或分发渠道改为 Mac App Store 时，重新评估对应选择并在本主题保留替代关系。一般工具栏新增不要求重做整份研究。外部 Apple 文档与本地 SDK 若冲突，记录实际版本并以最低支持环境真机测试收敛，不能无声提高最低系统。

<a id="update-log"></a>
## 六、更新记录

| 日期 | 变更摘要 | 关联模块 / 说明 |
| --- | --- | --- |
| 2026-12-28 | 补充定向滚动的限制与可选方案，同步 AppKit 和帧流验证依据 | R04、R06 |
| 2026-12-10 | 比较技术选择；补充 point/pixel、idle、contentsRect 与并发构建项依据并更新探针 | Apple 官方文档；SDKProbe；旧自有工程指纹 |
