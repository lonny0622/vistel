# 跨模块类型、操作与存储契约

| 状态 | 对应源码范围 | 创建日期 | 最后更新 |
| --- | --- | --- | --- |
| 像素、错误、基础租约与文档类型已进入源码 | Core 模型、Application ports 与 MacPlatform/UI 适配 | 2026-12-10 | 2026-12-31 |

<a id="authority"></a>
## 一、契约权威与通用约定

本篇定义新应用模块边界的完整提议。签名采用 Swift 记法但不是生产代码；下文记录类型的全部业务字段，内部 helper 不属于公共契约。实现创建公共 Swift 类型后，由同一次变更明确哪些定义转由源码维护，正文保留单位、时序、错误和所有权，不长期复制两份字段表。

P1-01 已将 `PixelSize`、`PixelRect` 的构造和 `VistelError`、`ErrorCode` 的定义交给源码维护。 [像素类型](../../Packages/VistelKit/Sources/VistelCore/Geometry/PixelGeometry.swift) · [错误类型](../../Packages/VistelKit/Sources/VistelCore/VistelError.swift)

所有 `throws` 操作仅对外抛 VistelError，取消归一为 `.cancelled`。可选字段明确为 `?`；没有声明默认的调用入参必须显式提供。异步方法最多一次终结；不在内部无限重试。下列数字必须有限、非 NaN。数值溢出在分配前返回 `.invalidInput`，不能通过整型环绕绕过上限。

| 基础类型 | 定义和校验 |
| --- | --- |
| SessionID、DocumentID、PinID、AnnotationID、ActionID、LeaseID、CandidateID、ManagedWindowID、OperationID、DiagnosticID、ViewTokenID、CaptureSnapshotID、ScrollTargetToken | 不同封装类型，值为 UUID；序列化用小写标准 UUID 字符串；不得互换 |
| RasterID | 仅当前进程有效的 UUID 句柄，不可持久化；指向 ImagePipeline 内不可变 raster |
| Revision、Epoch、Generation | UInt64；从 1 开始，单调增加；失效不复用；溢出结束对应会话 |
| DisplayID | CGDirectDisplayID 的 UInt32 值，仅当前系统枚举周期可用；恢复不得作为稳定主键 |
| SystemWindowID | CGWindowID 的 UInt32 值，必须同时核对 pid、epoch 与存在性 |
| PixelSize | 宽高为正，乘积溢出及源图上限在构造时检查 |
| PixelPoint | x、y: Double；原图左上原点，单位原图像素；可为亚像素 |
| PixelRect | 左上原点、有限坐标、正宽高；crop 必须落整像素 |
| LogicalRect / LogicalPoint | 同样的四/二个 Double 字段，单位 point；目标屏局部左上原点 |
| ScreenRect | x、y、width、height: Double；AppKit 全局 point，左下原点；正宽高 |
| ColorRGBA | red、green、blue、alpha: Double，范围 0...1，sRGB；默认红色 (1,0,0,1) |
| SessionToken | id: SessionID、generation: Generation；同一会话共享，不被模块自行创建 |

<a id="capture"></a>
## 二、采集、权限与临时窗口

P2-01 提供锁定单屏的 `captureFrozenDisplay`、基于窗口目录条目的 `captureFrozenWindow` 和使用原始栅格的确认入口。矩形的交互范围仍以屏幕 point 表示，确认前转换为 `CaptureRegion` 的整数像素矩形。采集前只读检查授权，未授权返回 `permissionDenied`。滚动流仍在 P5 接入。 [采集 port](../../Packages/VistelKit/Sources/VistelApplication/Ports/CapturePort.swift) · [ScreenCaptureKit 适配](../../Packages/VistelKit/Sources/VistelMacPlatform/Capture/ScreenCaptureService.swift)

| 类型 | 全部字段及语义 |
| --- | --- |
| PermissionService | 在主线程分别检查录屏、辅助功能和定向事件权限。结果只反映检查瞬间，不保证下一次操作成功 |
| CaptureSpace | displayID: DisplayID、epoch: Epoch、appKitFrame: ScreenRect、logicalSize: LogicalSize、pixelSize: PixelSize；LogicalSize = width/height: Double point，正数 |
| DisplayDescriptor | space: CaptureSpace、name: String、isMain: Bool；不持久化对象引用 |
| WindowDescriptor | id: SystemWindowID、pid: Int32、bounds: ScreenRect、title: String?、ownerName: String；title 只在 UI 临时使用，不写日志 |
| CaptureCatalog | epoch: Epoch、displays: [DisplayDescriptor]、windows: [WindowDescriptor]；epoch 仅在显示器/捕获空间配置改变时递增，普通刷新不递增；窗口变化单独验证 |
| CaptureMode | 枚举 display、rectangle、window、scroll。scroll 复用矩形框选，确认后不建立普通截图文档 |
| CaptureRequest | mode: CaptureMode、preferredDisplayID: DisplayID? = nil；nil 选鼠标所在屏 |
| CaptureRegion | space: CaptureSpace、pixels: PixelRect；正面积、整数边界且完全位于目标屏的像素网格内 |
| LeaseOwner | enum session(SessionToken)、document(DocumentID)、operation(OperationID)、view(ViewTokenID)；每份租约只有一个 owner |
| RasterLease | leaseID: LeaseID、rasterID: RasterID、size: PixelSize、byteCount: UInt64、owner: LeaseOwner；RGBA8、sRGB、预乘 alpha、左上逐行；byteCount ≥ width×height×4 |
| EncodedImageLease | leaseID: LeaseID、format: ImageFormat、size: PixelSize、bytes: Data、owner: LeaseOwner；不可变编码数据，字节数也进入共享预算，不得在 lease 结束后私留 Data |
| ByteReservation | leaseID: LeaseID、byteCount: UInt64、owner: LeaseOwner；分配前预算凭证，转为真实数据租约时不能重复计费 |
| EncodedInput | enum external(Data)、reserved(Data, ByteReservation)；前者仅限系统/文件输入边界，进入 app 的额外复制前预留预算；后者要求已覆盖输入 bytes |
| FrozenCapture | 记录快照与会话标识、目标屏、图像租约、采得帧的单调时间和可选窗口描述；确认消费此快照 |
| CapturedFrame | token: SessionToken、sequence: UInt64、monotonicNanos: UInt64、region: CaptureRegion、image: RasterLease、streamEpoch: UInt64；sequence 在会话内递增 |
| FrameHeartbeat | token: SessionToken、sequence: UInt64、monotonicNanos: UInt64、space: CaptureSpace、streamEpoch: UInt64；无新像素，不能伪造 RasterLease |
| FrameObservation | enum pixels(CapturedFrame)、idle(FrameHeartbeat)、interrupted(VistelError)；只有 complete 且像素有效的 SDK 帧可生成 pixels |
| WindowOwner | 枚举 session(SessionID)、document(DocumentID)、application |
| WindowRole | 枚举 selector、dimensionLabel、magnifier、toolbar、scrollControls、scrollPreview、editor、pin、settings、mainPanel；提示为父视图内子层，不注册独立提示窗 |
| EndReason | 枚举 completed、cancelled、permissionLost、displayChanged、locked、targetLost、quit |

```swift
// MacPlatform.PermissionService；状态供应用主面板展示，主动请求仅由用户按钮触发。
@MainActor var screenRecordingAllowed: Bool { get }
@MainActor var accessibilityAllowed: Bool { get }
@MainActor var directedEventsAllowed: Bool { get }
@MainActor func requestScreenRecordingPermission() -> Bool
// SystemSettingsOpener.screenRecording 或 .accessibility。成功只表示系统接受了跳转请求。
@MainActor func open() -> Bool
func enumerateCaptureCatalog() async throws -> CaptureCatalog
// Application.CapturePort，由 MacPlatform.ScreenCaptureService 实现。
func captureFrozenDisplay(in space: CaptureSpace, token: SessionToken) async throws -> FrozenCapture
func captureFrozenWindow(_ window: WindowDescriptor, token: SessionToken) async throws -> FrozenCapture
// ScreenCaptureService.makeStreamSource() 返回独立 FrameStreamPort 实现，流由单个会话独占。
func validate(_ region: CaptureRegion) throws
func startFrames(in region: CaptureRegion, token: SessionToken, streamEpoch: UInt64) async throws -> AsyncStream<FrameObservation>
func accept(_ frame: CapturedFrame) async throws -> CapturedFrame
func verifyFrame(in region: CaptureRegion, token: SessionToken, streamEpoch: UInt64) async throws -> CapturedFrame
func stopFrames(_ token: SessionToken, streamEpoch: UInt64) async
// WindowCoordinator / SessionCoordinator，均 MainActor
func startCapture(_ request: CaptureRequest) throws -> SessionToken
func register(_ window: NSWindow, owner: WindowOwner, role: WindowRole) -> ManagedWindowID
func endSession(_ token: SessionToken, reason: EndReason) async
```

冻结帧获取时核对显示器或窗口与 epoch。显示模式不采集指针，窗口过滤排除阴影。`rectangle` 和 `display` 从已显示的冻结帧确认，`window` 在候选获取成功并展示后才能确认。首次裁出的文档源图只包含选区，帧与文档的根坐标按裁出结果重新从 (0,0) 开始。 [冻结确认](../../App/Vistel/Composition/CompositionRoot.swift)

WindowCoordinator 在 app 层，endSession 对过期 token 无副作用；重复调用安全，只关闭相应 session 的窗口。取消先使 token 失效、停止生产者，清理 UI 的绘制/contents 绑定，再关闭该 owner 的 lease。应用设置与 document 窗口不会随任意采集会话关闭。

### 2.1 租约及 owner 生命周期

ImagePipeline 实现 Application.RasterPort。物理 buffer 在最后一份租约释放后回收；两个独立持有者分别取得 LeaseID。P1-02 实现 RGBA8 图像和预算预留，编码数据、裁剪与渲染按后续阶段扩展。已实现的类型及操作签名由源码维护。 [租约类型](../../Packages/VistelKit/Sources/VistelCore/Raster/RasterLease.swift) · [已实现的 RasterPort](../../Packages/VistelKit/Sources/VistelApplication/Ports/RasterPort.swift)

```swift
func reserveBytes(_ count: UInt64, owner: LeaseOwner) async throws -> ByteReservation
func openDocument(_ id: DocumentID, source: LeaseID) async throws -> RasterLease
func retain(_ leaseID: LeaseID, owner: LeaseOwner) async throws -> RasterLease
func release(_ leaseID: LeaseID) async
func releaseAll(owner: LeaseOwner) async
func crop(_ image: RasterLease, rect: PixelRect, owner: LeaseOwner) async throws -> RasterLease
```

retain 只接受仍存活的 raster lease，生成独立 LeaseID；release 幂等。releaseAll 关闭 owner，释放它已提交的图像租约，其他 owner 的独立租约保持有效。关闭的 owner 拒绝新分配和 retain，晚到导入返回 cancelled。在途预留持续计费，生产者须在缓冲解除引用后释放预留。预留成功转成图像时以新 LeaseID 交付，只计一次预算。所有成功返回的租约都由调用者负责释放；取消时仍需接收并释放晚到资源。 [ImagePipeline](../../Packages/VistelKit/Sources/VistelImaging/Raster/ImagePipeline.swift)

会话、操作和视图的 ID 只能在进程内新建，值拷贝共享同一生命周期。像素仓库按批清理已无任何持有者的关闭记录。仍持有旧 ID 的迟到任务继续被拒绝，同一会话不同代次独立判断。文档只登记活跃的 DocumentID。创建或恢复时由 openDocument 同时登记并取得源图租约，失败撤销登记。最后视图关闭即移除登记，单独解码 UUID 无法重新取得租约。

编码按进入像素仓库的顺序串行取得名额，排队时不提前预留输出。编码缓冲区按实际写入量几何扩容，不超过已预留的上限。仓库先独立持有输入租约并预留输出，随后等待 ImageCodec 编码，期间允许其他窗口访问像素。返回时重新检查取消、输出所有者及预留。失败释放预留，成功按实际长度计费，两条路径都释放独立输入租约。

startFrames 为每个 (token, streamEpoch) 创建新 OperationID，所有流帧先归该 epoch operation owner。bufferingNewest(1) 覆盖/丢弃/终止时处理 yield 的 dropped/terminated 并 release；取消消费者时已经入 buffer 的元素不能只依靠 yield 回收。消费者收到帧后必须调用 accept，核对完整帧与未领取记录，仅允许一次。先 retain 到 session owner，再 release 原 epoch lease；retain 若与 stop 竞争失败即丢弃，不借用失效像素。stopFrames 先停止生产者并 join 回调队列，再 releaseAll(epoch owner)，包括缓冲中从未被消费者确认的 lease；不会影响已 retain 的 session lease。恢复创建全新 epoch owner，不能累积上轮缓冲。独立 verifyFrame 直接返回 session owner 租约，由调用者释放，同样受取消与预算限制。该像素流与仅传纯值的 ScrollProgress 不同，不能套用其无资源清理语义。

采集流先归 epoch operation owner；接收者与拼接内部独立持有 session 租约；预览由 view owner 拉取并独立持有；识别/输出用 operation owner；原图由 document owner 独立持有。UI 先停止绘制、清除引用，再释放 view 租约；跨独立 Task 或超过借用调用的存活期先 retain，不能由父任务 releaseAll 释放消费者还在使用的同一份租约。开始新任务必须用新 OperationID。正常清理以具体 lease 为粒度；releaseAll 是 owner 终止时的兜底，不能当成另一持有者的 release。

<a id="document"></a>
## 三、文档、标注与输出

P1-02 的基础快照、视图 token 和文档读写入口定义已交由源码维护。快照为纯值，checkout 另持独立图像租约；标注、版本变更和输出事务随对应工作包实现。 [DocumentSnapshot](../../Packages/VistelKit/Sources/VistelCore/Documents/DocumentSnapshot.swift) · [DocumentStore](../../Packages/VistelKit/Sources/VistelApplication/Documents/DocumentStore.swift)

| 类型 | 全部字段及语义 |
| --- | --- |
| DocumentOrigin | 枚举 screenshot、scrollCapture、clipboard、restored；只描述来源，不携带用户原文 |
| StrokeStyle | color: ColorRGBA、width: Double；默认 width=3，范围 0.5...64 原图像素 |
| TextStyle | color: ColorRGBA、font: FontChoice、size: Double；FontChoice 首版仅 system，默认 size=20，范围 8...256 原图像素 |
| AnnotationKind | rectangle(rect: PixelRect, stroke: StrokeStyle)、ellipse(同前)、line(start/end: PixelPoint, stroke)、arrow(同前)、pen(points: [PixelPoint], stroke)、highlighter(同前)、number(center: PixelPoint, value: Int, stroke: StrokeStyle)、text(origin: PixelPoint, value: String, style: TextStyle)、mosaic(rect: PixelRect, blockSize: Int) |
| Annotation | id: AnnotationID、kind: AnnotationKind；数组顺序为非马赛克对象 z 顺序；所有字段必须有效 |
| ViewToken | id: ViewTokenID、documentID: DocumentID；每次 openView 生成，close 只能使用此 token |
| DocumentHandle | documentID: DocumentID、initialView: ViewToken；create 成功时恰好已有一个视图引用 |
| DocumentRead | snapshot: DocumentSnapshot、source: RasterLease；后台任务 checkout 后独立持有原图 |
| DocumentMetadata | id: DocumentID、origin: DocumentOrigin、sourceSize: PixelSize；独立身份元数据 |
| DocumentContent | source: RasterID、crop: PixelRect、annotations: [Annotation]、contentRevision: Revision；同一版本内容 |
| DocumentSnapshot | id: DocumentID、origin: DocumentOrigin、source: RasterID、sourceSize: PixelSize、crop: PixelRect、annotations: [Annotation]、contentRevision: Revision；所有几何在 source 坐标，不被 crop 平移重写；构造入参为 DocumentMetadata + DocumentContent 两个内聚值，表中为只读便捷访问，不能用 7 参数 init |
| EditMutation | 枚举 setCrop(PixelRect)、add(Annotation)、replace(Annotation)、remove(AnnotationID)；replace/remove 要求对象存在，add 要求 id 尚未存在 |
| EditTransaction | actionID: ActionID、expectedRevision: Revision、mutations: [EditMutation]；非空数组，整体成功或无修改 |
| Viewport | zoom: Double=1，范围 0.1...8，1 代表源像素:backing像素=1:1；panX/panY: Double=0，视图 point；revision: Revision；适应窗口是计算 zoom/pan，不保存为特殊非法值 |
| PinState | id: PinID、documentID: DocumentID、windowFrame: ScreenRect、viewport: Viewport、isAlwaysOnTop: Bool=true |
| RenderPurpose | 枚举 preview(maxLongEdge: Int)、export、ocr；preview 长边 1...2048，其余见限制；不同用途保持内容相同 |
| ImageFormat | 枚举 png、jpeg(quality: Double)；quality 范围 0...1，UI 默认 0.9 |
| ImageExportRequest | actionID: ActionID、documentID: DocumentID、expectedRevision: Revision、format: ImageFormat；图片复制固定 png |
| ExportReceipt | actionID: ActionID、documentID: DocumentID、revision: Revision、destination: ExportDestination；destination = clipboard(changeCount: Int) 或 file(URL) |

几何必须与原图相交；线端点、画笔点和文字原点夹到原图范围后提交，crop 全部位于原图，width/height ≥ 1。number 圆心位于图内，编号为 1 至 Limits.maxAnnotations。pen 与 highlighter 至少 1 点，单次最多 10,000 点，超出由同笔画简化，不分裂成多个 Undo；text 非空，最多 10,000 个 Unicode 标量。mosaic.blockSize 默认 12、范围 4...64 整数，区域至少 1 像素。箭头默认终点单头，长度 `max(8, 3×width)` 像素，张角 30°；头部也裁到 crop。任意错误使整个 EditTransaction 不提交。

```swift
// Application.DocumentStore actor；成功独立 retain 到 document owner，传入 lease 始终由调用方释放。
func create(image: RasterLease, origin: DocumentOrigin) async throws -> DocumentHandle
func openView(of id: DocumentID) async throws -> ViewToken
func checkout(_ id: DocumentID, owner: LeaseOwner) async throws -> DocumentRead
func snapshot(_ id: DocumentID) async throws -> DocumentSnapshot
func apply(_ change: EditTransaction, to id: DocumentID) async throws -> DocumentSnapshot
func historyState(_ id: DocumentID) async throws -> (canUndo: Bool, canRedo: Bool)
func undo(_ id: DocumentID, actionID: ActionID, expectedRevision: Revision) async throws -> DocumentSnapshot
func redo(_ id: DocumentID, actionID: ActionID, expectedRevision: Revision) async throws -> DocumentSnapshot
func closeView(_ token: ViewToken) async
func closeView(_ token: ViewToken, ifRevision revision: Revision) async -> Bool
// ImagePipeline actor；返回的租约由调用方释放。
func render(_ document: DocumentRead, purpose: RenderPurpose, owner: LeaseOwner) async throws -> RasterLease
// 编辑画布底图与裁剪区域像素尺寸一致，含马赛克，不含可编辑矢量对象。
// 仅供叠加同版本对象，不用于复制或 OCR。
func canvasBackground(_ document: DocumentRead, owner: LeaseOwner) async throws -> RasterLease
// Imaging 的 SDK bridge，仅 app/MacPlatform 使用，不进入 Application port；借用期由 view lease 保护。
func presentationCGImage(_ image: RasterLease) async throws -> CGImage
// ExportService 协调渲染和平台操作；保存 URL 由用户的保存面板返回。
func copyImage(_ request: ImageExportRequest) async throws -> ExportReceipt
func saveImage(_ request: ImageExportRequest, to url: URL) async throws -> ExportReceipt
// app 的 EditorController/PinController 负责下面的 UI 关闭事务；Application.ExportService 不持有 NSWindow。
@MainActor func copyAndClose(_ request: ImageExportRequest) async throws -> ExportReceipt
```

编辑器和贴图按裁剪后的原始像素尺寸生成底图。马赛克网格锚定原图，矢量标注按原图坐标绘制。滚动控制条可使用缩略图。Vision 分块只用于文字识别。

本地编辑器的单次手势通过 DocumentStore.perform 提交，检查预期版本并保留正常的撤销和重做历史。单次手势不分配可重试的 ActionID，不保留历史快照回执。携带 ActionID 的事务在调用方确认不再重试后用 finishAction 释放回执，之后不得复用该 ID。每份文档最多保留 512 个未确认的编辑回执，每个导出服务最多保留 512 个在途或未确认的请求。达到上限仍可重试原请求，新增请求返回 resourceLimit，释放名额后可继续。

导出请求先取得独立 checkout，并核对 `expectedRevision`。相同 ActionID 和参数的并发请求等待同一份输出，完成后重放原结果。编辑器仅在私有导出请求的最后一个调用方已消费成功或失败结果后调用 finishAction 释放回执，此后不得复用该 ID。独立调用方仍需重试时应保留回执。输出成功后，文档 actor 在同一次操作中比较 revision 并移除对应 ViewToken。只有移除成功且窗口仍绑定该 token 时，编辑器才关闭窗口。

首个 contentRevision 为 1；apply/undo/redo 均产生新 revision，不回退版本号。ActionID 在同一文档的回执存续期间去重，重复相同内容返回原 receipt；重复 ID 不同参数 `.invalidInput`。expectedRevision 不匹配返回 `.staleRevision`，不强行重试覆盖。create 的返回包含第一份 ViewToken，创建失败不发布文档或视图并回收内部 retain。openView 在原视图仍存活时递增；closeView 只删除匹配 token，重复关闭不下溢；最后视图关闭使 document owner 关闭，已 checkout 的 operation/view 独立租约仍有效。编辑器转贴图先 open 新 token，装配成功才 close 旧 token；失败只 close 新 token。checkout 在返回前再次核对源图 LeaseID，防止旧任务进入同一编号的新文档，否则释放自己取得的租约并返回 cancelled；普通 snapshot 仅供 UI 元数据，不能作为后台像素持有凭证。文档被关闭后新操作返回 `.notFound`。copyAndClose 按领域文档的 revision 复核关闭，剪贴板不能回滚；即使后续关闭失败也不能反向清空用户剪贴板。

<a id="scroll"></a>
## 四、滚动会话、拼接候选与 OCR 适配

| 类型 | 全部字段及语义 |
| --- | --- |
| ScrollMode | automatic、manual、mirror（投屏只观察画面） |
| ScrollRequest | token: SessionToken、region: CaptureRegion、mode: ScrollMode；范围确定后不可变 |
| ScrollTarget | id: ScrollTargetToken、window: WindowDescriptor、region: CaptureRegion、anchor: LogicalPoint、driver: ScrollDriver；driver = accessibility、directedEvent 或仅显式启用的 chromeWheel，后者的 anchor 为绑定时的真实指针位置；AX 元素由平台 registry 按 token 缓存 |
| CommittedImage | revision: Revision、size: PixelSize；只描述已提交结果，不含租约 |
| RunningProgress | mode: ScrollMode、image: CommittedImage、activeDurationNanos: UInt64、needsOverlap: Bool。暂停时间不计入 active duration。投屏等待重叠时仍在采集 |
| ScrollState | enum preparing、awaitingTarget、running(RunningProgress)、paused(progress: RunningProgress, reason: ScrollPauseReason)、finalizing(CommittedImage)、finished(documentID: DocumentID, reason: StopReason)、cancelled、failed(error: VistelError, partial: CommittedImage?) |
| ScrollPauseReason | user、targetChanged、ambiguousAlignment、layoutChanged、streamInterrupted、permissionLost、previewUnavailable |
| StopReason | userFinished、confirmedBottom、probableBottom、pixelLimit、memoryLimit、durationLimit |
| StitchCandidate | id: CandidateID、baseRevision: Revision?（首帧为 nil）、frameSequence: UInt64、shiftY: Int（原图像素向下新增为正）、overlap: Int、confidence: Double 0...1、projectedSize: PixelSize；内部候选 raster 的临时 lease 由 StitchEngine 管理 |
| StitchOutcome | committed(revision: Revision, size: PixelSize)、duplicate、rejected(ScrollPauseReason)；拒绝和重复都不增长高度 |
| ScrollProgress | token: SessionToken、state: ScrollState；纯值事件，不携带图像租约；首帧前允许 preparing/awaitingTarget，静态参考由采集 UI 自有租约展示 |
| OCRSnapshot | documentID: DocumentID、contentRevision: Revision、generation: Generation、image: RasterLease、sourceCrop: PixelRect；图像已扁平化，可缩小。整图映射为 crop.origin + OCR像素×crop尺寸/image.size；分块先加上在分析图内的偏移再做同一映射 |
| OCRStatus | idle、analyzing、ready、noText、unsupported、failed(VistelError) |
| OCRSessionKey | documentID: DocumentID、contentRevision: Revision、generation: Generation |

```swift
// Application.ScrollPort，由 MacPlatform 实现；nil 表示只能手动。
func resolveScrollTarget(for region: CaptureRegion, token: SessionToken) async throws -> ScrollTarget?
func position(of target: ScrollTarget, token: SessionToken) throws -> ScrollPosition
func releaseTarget(_ id: ScrollTargetToken) async
func scrollOnce(target: ScrollTarget, distance: Double, token: SessionToken) async throws
// Application.ScrollSession actor 拥有这些操作和进度；app.ScrollController 仅转发 UI 动作。
func startScroll(_ request: ScrollRequest) async throws
func scrollProgress(for token: SessionToken) throws -> AsyncStream<ScrollProgress>
func confirmScrollTarget(_ token: SessionToken, mode: ScrollMode? = nil) async throws
func previewScroll(_ token: SessionToken, at revision: Revision, owner: LeaseOwner) async throws -> RasterLease
func step(_ token: SessionToken) async throws
func pauseScroll(_ token: SessionToken) async
func resumeScroll(_ token: SessionToken, mode: ScrollMode) async throws
func finishScroll(_ token: SessionToken) async throws -> DocumentHandle
func cancelScroll(_ token: SessionToken) async
// ScrollMeasuring 只读借用当前输入，不消耗候选序号或发布结果。
func measure(_ frame: CapturedFrame) async throws -> StitchAlignment
// Application.StitchPort，由 Imaging.StitchEngine actor 实现；每 session 一个实例，由注入的 factory 构造。
func begin(_ frame: CapturedFrame) async throws -> CommittedImage
func propose(_ frame: CapturedFrame, mode: ScrollMode) async throws(VistelError) -> StitchCandidate
func commit(_ candidate: CandidateID, expectedRevision: Revision?) async throws -> StitchOutcome
func discard(_ candidate: CandidateID) async
func preview(at revision: Revision, owner: LeaseOwner) async throws -> RasterLease
func finalize(owner: LeaseOwner) async throws -> RasterLease
func end() async
// OCRCoordinator MainActor；发布 OCRStatus，selectedText 读取绑定的选区。ImageAnalysis 留在 SDK 适配层。
@MainActor func enterOCR(_ input: OCRSnapshot) async throws -> OCRSessionKey
@MainActor func selectedText(for key: OCRSessionKey) throws -> String
@MainActor func copySelectedText(for key: OCRSessionKey) throws -> Bool
@MainActor func exitOCR(_ key: OCRSessionKey)
```

每个 ScrollSession 独占一套 ScrollResources，含 ScrollCapturePort、RasterPort、DocumentStore 与独立 StitchPort 工厂。ScrollClock.nowNanos() 提供单调时间，sleep(untilNanos:) 使用同一时基的绝对截止时刻，可取消。ScrollCapturePort.prepare(_:) 只检查请求，open(_:epoch:) 返回首帧及实际模式，交出一份 session 租约。调用者用完释放。stop(_:epoch:) 只停止对应批次，end(_:) 终结该会话输入。首次打开遇到可重试的采集失败只停止当前批次，等待用户重新确认。引擎持有独立租约，终结时即使 session owner 已释放，仍可交付普通文档或预览失败时的 partial。失败后调用 cancelScroll 仅释放结果，不改变终态。

startScroll 只准备并进入 awaitingTarget；用户激活目标后由非激活控制条调用 confirmScrollTarget，验证成功且取得首帧才 running。resumeScroll 仅从 paused 恢复。

scrollOnce.distance 单位为目标屏局部 point，正数向下，范围 (0, 有效选区高×0.5]；返回仅代表动作已投递，移动结果由后续图像确认。每次重新验证 pid/window/空间和前台焦点，不匹配返回 targetLost 且不投递。resolveScrollTarget 不申请权限，不可验证时返回 nil；无辅助功能时不试探发送事件。

ScrollSession 向 UI 提供 AsyncStream<ScrollProgress>，最多一个订阅者，bufferingNewest(1)，创建时立即发当前状态。流仅传值，丢帧和终止无需回收 buffer 中的图片。UI 取得 image.revision 后调用 ScrollSession.previewScroll，由其委托 StitchPort.preview，只有 revision 仍匹配才展示；旧 preview 及晚到结果由 view owner 明确释放。订阅取消使滚动暂停。failed/cancelled/finished 为终态；暂停、取消幂等，重复 finish 返回同一 DocumentHandle，不创建第二个视图引用，取消后 finish 返回 cancelled。

StitchPort.begin 独立 retain 首帧，建立 revision=1；后续 propose 也独立 retain 候选但不修改累计图，一次只保留一个候选。新候选先 discard 旧的；commit 校验 token/revision/预算，成功原子递增 revision，重复 candidate 返回原结果，失败无修改。finalize 仅在已停止采集、无候选时返回调用者 owner 的独立结果租约；end 幂等释放引擎内部租约。UI 不直接操作 engine，ScrollSession 通过 ports 管理它，避免 Application 反向导入 Imaging。

StitchEngine 仅接收同会话同选区、批次不回退且序号递增的会话帧。提议时先检查投影尺寸，提交前预留实际行字节数。拒绝候选的 shiftY、overlap 和 confidence 均为零，重复帧为零位移且有重叠；两者均维持原图及 revision。提交回执按候选与基础版本重放。preview 按最长边 2048 像素等比缩小，finalize 保留原尺寸，二者都向调用方交付独立租约。

ScrollLiveInput 独占 FrameStreamPort 与当前自动目标，step 只允许在 running 时调用。驱动投递、等待和独立验证共享一个可取消动作，结束前不启动下一轮。ScrollPosition 为 unknown、belowMaximum、maximum，只有重新核验过的 AX 垂直滚动条有效数值能报告最大值。时限、像素和预算上限触发已有图的正常终结流程，重复 finishScroll 可获取同一结果。

ScrollPort 在 MainActor 隔离。attemptScroll 是 scrollOnce 的封装，成功返回 automatic，驱动不可用或辅助功能权限丢失时释放目标并返回 manual。遇到 targetLost、displayChanged 或取消向上传递错误，不能重新定位或重投。调用方在暂停或结束时 releaseTarget。实际投递在最后一次取消检查之后同步执行。

ScrollTargetToken 只在当前 session 存活；AX/事件 driver 每步通过 registry 核对 session、pid/window/边界/前台，旧元素或移动触发 targetLost。重开采集递增 streamEpoch，旧 epoch 事件仅释放不处理。暂停可保留但不得使用缓存，恢复必须重验证；重新解析先 release 旧 token，结束时清除该 session 的所有缓存。输入距离是请求，不等于实际位移，调度只根据测得位移校准。具体焦点与静止证据规则见长截图主题。

enterOCR 成功指分析已完成且绑定当前图；无文字以 noText 正常状态处理。OCRSnapshot.image 在退出或分析失效后释放。key 不匹配时 `.staleRevision`；无选区 copySelectedText 返回 false、不改剪贴板；成功为 true、保留界面，写失败抛 `.clipboardFailed`。识别文本只在 MainActor 与当前 overlay 生命周期内存在，不写数据库。

<a id="storage"></a>
## 五、设置与恢复文件

P6-01/02 的设置、贴图和原图引用定义已交由 [设置类型](../../Packages/VistelKit/Sources/VistelCore/Preferences/Settings.swift)、[恢复类型](../../Packages/VistelKit/Sources/VistelCore/Preferences/RecoveryManifest.swift) 和 [持久化端口](../../Packages/VistelKit/Sources/VistelApplication/Ports/PersistencePort.swift) 维护。下表约定磁盘兼容性。

应用数据根下 `Settings/settings.json` 保存设置，`Recovery/manifest.json` 与 `Recovery/manifest.previous.json` 保存当前及上一份有效恢复清单，`Recovery/blobs/<sha256>.png` 保存原图。设置持久化为 UTF-8 JSON，schemaVersion=1。loadSettings 返回 SettingsLoad（ready(SettingsV1)、missing、corrupt(DiagnosticID)、incompatible(schemaVersion: Int)），不能把后三种转成有清理权限的 ready。UI 可使用默认值展示，但不自动覆写坏/新格式文件，也不因默认恢复关闭而删除恢复数据。可恢复的单字段缺失只在已验证当前 schema 后使用默认并记录诊断。恢复是另一份 JSON，不与设置共享写事务。SettingsV1 的磁盘字段保持下表，但公开构造器采用 init(validating: SettingsDraft, generation: UInt64)，SettingsDraft 分 CapturePreferences（capture/pin/scrollPause hotkey）、PinPreferences（恢复开关和清理意图）、AnnotationPreferences（描边/文字/马赛克）三组值；schemaVersion 固定 1，解码 init(from:) 单独验证，不引入十参数构造器。

| 文件/记录 | 全部字段与默认 |
| --- | --- |
| SettingsV1 | schemaVersion: Int=1、generation: UInt64=1、recoveryCleanup: RecoveryCleanup=preserve、restorePinsOnLaunch: Bool=false、captureHotkey: Hotkey?=F1（122 / 0）、confirmCaptureExit: Bool=true、pinHotkey: Hotkey?=nil、scrollPauseHotkey: Hotkey=Ctrl+Option+P（keyCode 35 / modifiers 6144）、defaultStroke: StrokeStyle、defaultText: TextStyle、mosaicBlockSize: Int=12 |
| RecoverySource | enum current、previous |
| RecoveryLoad | enum disabled、empty、loaded(RecoveryManifestV1, source: RecoverySource)、protected(VistelError)；异常/未知格式保留磁盘数据 |
| RecoveryCleanup | enum preserve、requested(actionID: ActionID, settingsGeneration: UInt64)；仅用户主动关闭恢复时持久化 requested，默认 preserve |
| RecoveryDeletionAuthorization | actionID: ActionID、settingsGeneration: UInt64；由 PinRecoveryStore 在对应 ready/关闭设置及 requested 匹配时生成，不可由默认值伪造 |
| Hotkey | keyCode: UInt32、modifiers: UInt32（仅 Carbon 注册支持的 command/option/control/shift 掩码，仅 F1–F12 可无修饰键）。旧版截图键缺失或 null 时使用 F1，缺少退出确认字段时默认开启。保留贴图热键未设置的语义 |
| RecoveryManifestV1 | schemaVersion: Int=1、generation: UInt64、writtenAt: String（UTC ISO8601）、pins: [PersistedPinV1]；同代完整快照，正常为空数组 |
| PersistedPinV1 | pinID: PinID、document: PersistedDocumentV1、windowFrame: ScreenRect、viewport: Viewport、isAlwaysOnTop: Bool、displayHint: UUID?，在 JSON 中写为小写 UUID 字符串，兼容旧大写值，缺省表示无位置提示 |
| PersistedDocumentV1 | documentID: DocumentID、blob: BlobRef、crop: PixelRect、annotations: [Annotation]、contentRevision: Revision；sourceSize 由 blob 校验，不保存 RasterID；origin 恢复为 restored，不持久化 Undo/Redo |
| BlobRef | name: String（64 位小写 SHA256 加 `.png`，拒绝路径分隔和 `..`）、sha256: String、size: PixelSize、byteLength: UInt64；像素/解码大小也需校验 |

恢复只保存当前内容与视口，不恢复 Undo/Redo 历史，避免误称完整编辑会话恢复。开启恢复后图片按 BlobRef 校验，全部引用只允许指向应用自身 `Recovery/blobs/`，不从任意路径读取。文件使用用户私有目录权限；不含账号、授权或激活字段。锁屏不自动导出图片。具体原子写入和清理顺序在 [持久化设计](../01-architecture/20261210-system-design.md#persistence)。

```swift
// MacPlatform.PinRecoveryStore 是设置、恢复与清理的唯一串行 actor；helpers 不另建队列/actor。
func loadSettings() async throws -> SettingsLoad
func saveSettings(_ settings: SettingsV1) async throws -> SettingsV1
func setRestoreEnabled(_ enabled: Bool, actionID: ActionID, expectedGeneration: UInt64) async throws -> SettingsV1
func loadRecovery() async throws -> RecoveryLoad
func writeBlob(_ image: EncodedImageLease, generation: UInt64) async throws -> BlobRef
func readBlob(_ ref: BlobRef, owner: LeaseOwner) async throws -> RasterLease
func beginRecovery(_ operation: OperationID, generation: UInt64) async throws
func saveRecovery(_ pins: [PersistedPinV1], generation: UInt64, operation: OperationID) async throws
func cancelRecovery(_ operation: OperationID) async
func retryCleanup() async throws -> SettingsV1?
```

saveSettings 只更新普通参数，generation 作为乐观校验，不能自行改 restore/cleanup；Store 返回递增后的版本。恢复开关只走 setRestoreEnabled，串行执行持久化请求和清理；失败保留 pending action。后续普通设置更新若恢复仍关闭，要保留同一用户 actionID 并重绑定当前 generation；重新开启则原子撤销 pending 请求，旧清理授权失效。启动读失败（包括 ioFailed）都不能取得删除授权。

writeBlob 重新检查设置代次与开关，仅接受活跃 PNG 编码 lease，不消费输入 lease，PNG 编解码委托 ImageCodecPort；BlobStore 只做字节校验/落盘，不重复解码。readBlob 先将引用记为在途，再经 RasterPort.reserveBytes 在分配 Data 前预留编码输入预算，读到的字节以 reserved 输入交给 ImageCodec 解码，成功租约交给指定 owner；只读解码不属于提交/GC 临界区，期间引用的 blob 仍须保留。PinRecoveryStore 串行持有整个提交与 GC 临界区，不在中间 await 外部服务；编码在锁定提交前完成，重新核对设置 generation 后提交，关开关或取消能拒绝旧快照。

设置代次与清单代次独立。beginRecovery 以当前设置代次登记操作，在途原图按编码租约的操作 ID 保留到提交或取消。仅最新操作可提交，Store 在串行区内分配清单代次和 UTC 时间。清单读写上限 16 MiB，设置读取上限 64 KiB，超过上限禁止自动覆盖。

恢复写入先保证全部 blob 已原子落盘，再将新清单写临时文件并 flush。若 current 存在且有效，复制其内容到 previous.tmp、flush 后原子替换 previous；current 始终保留。最后以原子 rename 覆盖 current。各步骤失败保留原 current，孤立临时文件延后回收。current 缺失或校验失败时尝试已验证的 previous；未知 schema 则整体保护而非自动回退/重写。启动返回恢复来源及诊断，不能静默覆盖新格式。current、previous、在途提交和正在读取的 blob 都不得被 GC 删除。

最新登记的恢复操作新增 PNG 触及 1 GiB 配额时，若两份清单各自缺失或完整可解析，按上述引用集回收恢复目录内未引用的规范命名 PNG，再尝试写入一次。仍超额则报告容量错误。清单损坏、存在被拒条目或版本未知时禁止这次回收。未登记的独立写入不能触发回收。

clearRecovery 和删除授权仅在 PinRecoveryStore 内可见。retryCleanup 从磁盘重新核对请求，不接受调用者传入删除凭据。loadRecovery 在恢复关闭时返回 disabled，不隐含删除。只有用户主动关闭恢复产生、且仍匹配已持久化 generation 的 requested 授权，才可 clearRecovery；崩溃后重试仍须 ready 设置与该请求匹配。missing/corrupt/incompatible 统一 preserve；将来重设默认设置也不得凭默认 false 构造清理请求。删除成功再原子清除 requested。手动导出的文件不在清理范围。未知恢复 schema 保护所有 blob，用户明确清除前不迁移或 GC。

### 5.1 编解码与剪贴板边界

```swift
// Application.ImageCodecPort，由 Imaging.ImageCodec 实现；唯一 ImageIO 编解码入口。
func decode(_ input: EncodedInput, owner: LeaseOwner) async throws -> RasterLease
func encode(_ image: RasterLease, format: ImageFormat, owner: LeaseOwner) async throws -> EncodedImageLease
// MacPlatform.ClipboardReader / ClipboardWriter：已有 bytes 写入，不提供懒 provider。
@MainActor func readImageData() throws -> Data
@MainActor func writePNG(_ image: EncodedImageLease) throws -> Int
@MainActor func writeText(_ text: String) throws -> Int
// MacPlatform.FileImageWriter，独立的用户导出路径 owner，不写恢复区。
func writeImage(_ image: EncodedImageLease, to url: URL) async throws
```

decode 支持受限的 PNG/JPEG/单页 TIFF 输入（TIFF 仅用于兼容剪贴板，不作为输出格式），用 ImageIO 元数据先验证格式/尺寸。decode 验证 reserved 凭证与 owner/字节数匹配，external 输入先限长且取得预算；两者均先检查输入字节上限和 ImageIO 元数据尺寸、再解码/校正方向/转 sRGB；超过像素预算不全图解码。readImageData 只读取支持的图片数据，不跟随剪贴板文件 URL 或网络地址。平台取得系统 Data 后立即限长，SDK 内部占用需额外测量，不能计作已完全受预算约束。encode 预留编码预算，失败释放临时数据；caller 在写入/保存完成后释放编码 lease。

首版图片复制只提前生成并写入 PNG，不同时生成 TIFF，也不使用延迟剪贴板 provider。writePNG 成功代表 setData/writeObjects 已接受独立编码数据，图片关闭后不再依赖 document/source lease。OS 自身剪贴板副本不归 app 释放；app 自有编码 bytes 必须计入共享预算。OCR Cmd-C 由 app TextSelectionCommands 在窗口命令分派前处理，读取当前选择模型的 selectedText 并经统一 writeText；系统菜单 Copy 也路由同一动作，禁止绕过 clipboardFailed 语义。空选区无操作。

<a id="errors"></a>
## 六、错误分类与处理方

`VistelError` 携带稳定操作名、可重试信息与脱敏诊断标识。UI 文案本地化映射，OS 原始错误仅记录 domain/code 与脱敏上下文。 [错误字段](../../Packages/VistelKit/Sources/VistelCore/VistelError.swift)

| ErrorCode 枚举值 | 失败后状态与处理方 |
| --- | --- |
| invalidInput | 未改变状态；调用者修正几何/参数，不自动重试 |
| permissionDenied | 采集不开始或暂停；CompositionRoot/Shell 展示具体缺失权限和设置入口 |
| unsupported | 功能禁用、其他编辑可用；UI 不宣称已完成 |
| notFound / targetLost / displayChanged | 保留已有文档；取消选择或暂停滚动并重新定位 |
| staleRevision | 不提交旧结果；UI 刷新快照，禁止覆盖新编辑 |
| busy | 保留现有会话；用户结束或暂停后再发起 |
| noOverlap / ambiguousAlignment / layoutChanged | 不提交候选，进入 paused；可完成已有结果 |
| timeout / captureFailed / analysisFailed | 当前任务结束/暂停，数据保留；显式重试而非无限循环 |
| resourceLimit | 停止新增分配，保留最后已提交状态；显示具体上限 |
| clipboardFailed | 保留窗口，允许重试；不执行 close |
| ioFailed / incompatibleSchema / corruptData | 不覆盖有效旧文件；PinRecoveryStore 隔离错误并告知 UI |
| cancelled | 终止该任务，静默清理；不自动恢复或弹系统失败对话框 |

<a id="limits"></a>
## 七、首版资源与时间上限

下表是拟定默认保护值，需通过实施文档的基准实测后调整；不是性能实测结果。实现、测试与用户提示共用 Limits 配置，不能散落魔法数字。

| 项目 | 默认与边界 |
| --- | --- |
| 单张源图/长图 | ≤ 40,000,000 像素，最长边 ≤ 60,000 px；RGBA 单缓冲约 160 MB（十进制） |
| 单图渲染额外缓存 | 同时最多 2 个全尺寸工作缓冲；必须先预留，再分配 |
| 可追踪图像/编码数据总预算 | 512 MiB，包括原图、拼接、渲染和 app 持有的编码 bytes；不是 RSS，SDK/系统剪贴板/字体等额外内存另测 |
| 编码输入/输出数据 | 单份 ≤ 192 MiB，解码前读尺寸再预留像素预算；过限报 resourceLimit 并保留文档 |
| 文档数量 | 同时最多 20 张；受总像素预算更早限制时拒绝新图并保留旧图 |
| Undo/Redo | 每文档合计最多 100 个已提交命令；总标注最多 2,000 个 |
| 长截图帧与任务 | 采样目标 8 fps；原始待处理帧最多 1 个，动画缩略帧最多 4 张且每张 ≤ 512 px 长边；同时最多一个滚动会话 |
| 长截图持续时间 | 单调时钟累计活跃时间 120 s，包含准备、确认后打开采集流、运行和最终成图。暂停或等候用户操作不计，到限完成已有结果 |
| Preview | 长边 ≤ 2048 px，更新目标 5 Hz，最新覆盖，不形成无界队列 |
| OCR | 单次分析输入 ≤ 12 Mpx，整图 VisionKit 另遵守实测平台尺寸限制；长图分块只保留一个在途识别输入，源图服从 raster 预算。底层请求最多一个运行，超时 UI 为 10 s |
| 恢复区 | ≤ 1 GiB 编码数据；超限不丢弃已打开图，提示停止新增恢复项；保存设置/清单单文件 ≤ 16 MiB |
| 操作超时 | 单帧捕获 3 s；单滚动等待 1.2 s；显式退出等待恢复落盘最多 2 s；超时晚到结果丢弃 |

<a id="update-log"></a>
## 八、更新记录

| 日期 | 变更摘要 | 关联模块 / 说明 |
| --- | --- | --- |
| 2026-12-31 | 补充投屏采集模式、重叠状态和候选提案模式参数 | ScrollMode、RunningProgress、StitchPort |
| 2026-12-30 | 补齐荧光笔路径与序号圆心、编号范围 | AnnotationKind、DocumentValidator |
| 2026-12-30 | 同步权限适配、文档重开、待确认回执上限、原尺寸底图和显示器 UUID 格式 | R02、R06、R08、A11 |
| 2026-12-30 | 补充编码预留、关闭记录、单次编辑和导出回执的生命周期 | R02、R08、P7-02 |
| 2026-12-30 | 限定恢复区配额回收和重试条件 | PinRecoveryStore、BlobStore |
| 2026-12-30 | 明确滚动时钟的绝对截止时间与采集重试条件 | ScrollClock、ScrollSession |
| 2026-12-29 | 补充 F1 默认值及退出确认偏好 | SettingsV1 |
| 2026-12-29 | 明确画布底图保留裁剪后的像素尺寸 | ImagePipeline.canvasBackground |
| 2026-12-26 | 补充手动启用的 Chrome 驱动与锚点语义 | ScrollTarget |
| 2026-12-22 | 统一清单上限为 16 MiB，按恢复区 1 GiB 预算核对写入 | P7-02 |
| 2026-12-22 | 收窄清理接口，显式操作并持久化后才可删除 | P6-04 |
| 2026-12-22 | 明确清单代次与在途原图保护 | P6-03 |
| 2026-12-22 | 登记设置、快照类型与原图写入代次保护 | P6-01/02 |
| 2026-12-22 | 补充长截图入口和确认时选定手动或自动 | P5-06 |
| 2026-12-22 | 补充会话单步调度、无副作用测量和滚动位置证据 | P5-05 |
| 2026-12-22 | 说明候选领用、重放及有界预览 | P5-04 |
| 2026-12-22 | 登记 FrameStreamPort 接口、独立验证和一次性领取 | P5-03 |
| 2026-12-22 | 登记滚动驱动降级与目标失效的区别 | P5-02 |
| 2026-12-22 | 补充会话与首帧交接、时钟及 partial 生命周期 | P5-01 |
| 2026-12-21 | 登记历史可用状态与画布底图接口 | P3-02 |
| 2026-12-10 | 定义完整契约并按 Claude P1/P2 补齐所有权、ports、互斥状态、恢复保护及统一输出 | 各领域设计；当前设计权威 |
