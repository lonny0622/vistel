# Claude 设计与工程规范评审

| 状态 | 对应源码范围 | 创建日期 | 最后更新 |
| --- | --- | --- | --- |
| P1/P2 已修订；最终复核因 Claude 会话额度受阻 | 37 文件冻结基线：设计、规范、配置、检查脚本和探针 | 2026-12-10 | 2026-12-10 |

<a id="scope"></a>
## 一、执行范围与结论

用户通过 multi-model-dev 要求 Claude review 本次设计，并授权把 ScreenPin 加入持久共享规则。Claude Code 2.1.311 经 Lima 在独立副本只读评审，模型 claude-opus-5-5、high，英文调用、中文整理。首轮加同会话引用补查总计 626.65 秒；两轮均成功，无权限拒绝。宿主与 VM 的 37 个输入文件逐个 SHA256 一致，评审后这些文件未被 Agent 改动，VM Git 状态干净。此 Git 仅为 VM 合成基线，当时宿主未初始化 Git；本轮已初始化独立 main，复核通过后按用户授权提交。

Claude 未提出 P0 级缺陷，保留 6 项 P1 和下文 P2。其认为五模块分层和大部分文件职责是合理的，主要问题是生命周期契约与跨层接入缺口；无需靠继续增加目录解决。下文二、三节保留初始发现和建议作为历史依据；当前处理状态及对应修订见第四节。

引用对应[冻结基线](assets/claude-reviewed-baseline.json)，后续状态/报告维护可能改变当前行号。可追溯来源为[英文首轮报告](assets/claude-design-review-en.txt)、[同会话定位与证据校正](assets/claude-citation-corrections-en.txt)和[执行元信息](assets/claude-review-metadata.json)。R2 校正优先：首轮中的三处探针行号及若干未经验证的平台断言已被纠正或撤回。

<a id="priority-one"></a>
## 二、P1：实现前需要明确的契约

<a id="p1-input-focus"></a>
### 2.1 长截图的焦点、滚轮穿透与暂停输入缺少闭环

位置：`docs/01-architecture/20261210-system-design.md:52,77`；`docs/02-domains/20261210-scroll-capture.md:17,21,40`；`docs/03-contracts/20261210-domain-contracts.md:148`。

框选时 ScreenPin 获得焦点，自动滚动又要求目标应用位于前台；目标在前台时，Esc 如何回到 ScreenPin 未定义。手动滚动时也未明确蒙层是否穿透滚轮，以及点击控制条会否抢走焦点。结果可能是首步被 targetLost 拒绝、Esc 无法暂停或滚轮被蒙层截获。

建议明确滚动期间的 click-through 蒙层、non-activating 控制面板、目标前台交接及暂停输入机制，作为首轮平台验证的退出条件。Claude 已撤回“macOS 14 禁止应用激活另一应用”的绝对断言；目前高置信的是文档缺口，具体激活限制仍需实测。

<a id="p1-bottom-evidence"></a>
### 2.2 “无新帧”未与“到底零位移”区分

位置：长截图主题 `:41,62,64`；契约 `:222`。

流程等新帧后才继续，又要求连续零位移帧判定到底；若到底后屏幕没有变化、没有新的有效像素到达，就可能先触发 1.2 秒超时并暂停。规格没有说明 stream idle、无新像素、无位移和真正流故障分别如何计入证据。

建议定义滚动已投递后的静止证据与真正超时，或按需要取得单帧验证；用 fake source 验证“滚动后静止 → 到底”和“流失效 → 暂停”不混淆。SCStream idle 的具体行为并未由项目运行证据证明，保留为平台验证项，不宣称已复现故障。

<a id="p1-lease-ownership"></a>
### 2.3 Raster lease 与文档视图引用的获取、转交和清理不完整

位置：契约 `:42,64,95–98,106,121,137,150`；系统架构 `:50,52`；截图编辑主题 `:43`。

契约要求拼接引擎独立持有图像，但没有获取第二份 lease 的 API；lease 没有 owner，取消或晚到回调漏释放时无法统一回收。进度流携带 preview lease，但缓冲覆盖、终止与消费者仍在绘制时的释放边界未完全定义。文档只有 closeView 递减，没有与之匹配的 openView/视图 token，编辑器转贴图或恢复时可能引用失衡。

建议补充 retain/owner 及统一清理规则，明确所有权转交；进度流考虑仅发送已提交 revision，由消费者拉取并持有 preview；视图以成对 open/close token 管理。必须避免 releaseAll 回收仍由另一个 owner 正当持有的图像。此项为高置信契约缺口，现无生产实现可证明已经泄漏。

<a id="p1-stitch-port"></a>
### 2.4 Application 调用 Imaging 拼接能力缺少允许的接口

位置：源码组织 `:59–60,216–222,246`；`config/quality/layout.json:232–235,267–277,283–291,322`；契约 `:130–140`；编码规范 `:48`。

ScrollSession 归 Application，StitchEngine 归 Imaging；Application 只能导入 Foundation/Core。现有 Ports 清单没有拼接能力，契约又把滚动入口列在 UI ScrollController 上，容易导致越层依赖或把状态机搬到 UI。

建议明确 Application 所需的 stitching port（propose/commit/discard/finalize），或让 Application 拥有候选状态、Imaging 提供纯计算与画布能力；ScrollController 保持薄 UI 适配。该接口由 Application 定义、Imaging 实现，不能让 Application 反向导入 Imaging。

<a id="p1-recovery-safety"></a>
### 2.5 设置异常与“用户关闭恢复”未区分，可能误删恢复数据

位置：契约 `:159,183`；系统架构 `:66,72,81`。

非法设置回默认值，而恢复默认关闭；关闭恢复又会调度清理。若设置损坏或旧版遇到未知 schema，未定义的错误处理可能把“无法读取用户选择”当成“用户选择关闭”，导致清理已保存贴图。

建议显式区分有效设置、缺失、损坏和不兼容版本。只有有效设置确认为关闭，或用户主动关闭时才能执行对应清理；未知/损坏时本次禁用恢复但保护已有恢复区。高置信的是删除条件缺少可信状态来源，并非已有应用发生了数据丢失。

<a id="p1-ocr-canvas"></a>
### 2.6 OCR overlay、自定义画布和长图显示的映射策略未定全

位置：OCR 主题 `:19,35–37`；源码组织 `:112,136–137`；layout.json `:72,115–116`；契约 `:212`；系统架构 `:61`；探针实际位置为 `research/probes/AppleSDKProbe.swift:46–48`。

OCR 设计以 NSImageView/trackingImageView 绑定 overlay，目录设计使用 CanvasView/CanvasTransform 管理缩放与平移，却没有明确二者的宿主关系、内容矩形和长图跨视口拖选。允许最长 60,000 px 的图像，但缺少可实现的显示路径。探针只证明 trackingImageView 的接口可编译。

建议选定并验证 image view 与 canvas 的组合方式或 contentsRect 映射，明确长图的可视区域绘制及拖选自动滚动；以 20,000 px 长图缩放、平移、跨多屏高度拖选并复制作为平台验证场景。

Claude 已撤回“NSImageView 不能与自定义画布结合”和“GPU 纹理上限意味着长图不能显示”的断言。P1 保留依据是 R04 的交互契约尚不完整；实际不可用的置信度低，必须真机验证。

<a id="priority-two"></a>
## 三、P2：需要整理或验证的边界

<a id="p2-contracts"></a>
### 3.1 契约名称、文件职责和状态建模

- 契约中的 ScreenPinPlatform、PersistenceStore、RenderService、CaptureService、AppShell 与实际目录名称有漂移，需统一或定义概念到实现的映射，避免严格文件清单与概念名互相冲突。
- 编解码能力缺少明确 owner，BlobStore 与导出可能各自实现；剪贴板只有 ClipboardWriter，缺少读图入口；ScrollTarget 未明确平台侧 AX 对象缓存的关联 token。
- CaptureSelection、ScrollProgress 通过多个可空字段表达互斥状态，与 enum 防非法状态的编码要求有张力。应明确验证器或改为有关联值的状态，避免巨型参数构造。SwiftLint 对 init 参数的具体计数仍未验证。
- identifier_name 最短 3 字符与契约的 ax、规范允许的 i/j 冲突，应统一例外或名字；相关配置位置为 `scripts/quality/configuration.py:23–24`。

<a id="p2-product"></a>
### 3.2 截图与滚动行为

- 框选确认后重新采集可能失去用户最初看到的菜单、hover 或视频帧；冻结快照与再次采集的产品语义需明确。
- 当前仅向下长截图，飞书聊天需先定位起点并面对虚拟列表重排；是否满足实际历史记录操作习惯需验证。
- Claude Code 目标要明确为桌面客户端、终端内界面或两者，不能用模糊名称完成 A08 验收。
- 滚动投递量与实际移动不应等同；建议依据已测位移校准并等待滚动收敛。
- 120 秒限制未定义暂停时间是否计入。

<a id="p2-persistence"></a>
### 3.3 恢复文件与剪贴板

- current/previous 两份 manifest 轮换的中断恢复未定全；需定义 current 缺失或损坏时是否回退 previous。
- PinRecoveryStore、BlobStore、AtomicFileWriter 之间应指定唯一串行写入与清理 owner，不能只分别保证各自线程安全。
- TIFF 兼容数据可能超出追踪的 raster 内存预算；延迟提供剪贴板数据又可能依赖已关闭文档。建议提前生成独立 PNG 数据，其他格式从其安全派生。首轮“约 160 MB”仅是原始 RGBA 算术估计，不能当成实际 TIFF 占用。
- 系统 OCR overlay 的 Cmd-C 与自定义 copySelectedText 的优先级、错误处理需要统一。

<a id="p2-build"></a>
### 3.4 构建与研究探针

- app/package 的默认 actor isolation 与相关并发选项应明确固定并由真实工程核对；首轮关于 Xcode 模板默认值的说法未经本项目证实。
- 探针中的显示分辨率和捕获排除项是研究示例，不可原样视作生产配置。`config.width/height` 在探针 `:21–22`，固定 window 排除列表在 `:17`；SCDisplay.width 的单位须核实，不能直接宣称已经半分辨率捕获。

<a id="p2-gates"></a>
### 3.5 质量检查的实际覆盖

- layout.py 的 IGNORED 按路径分量匹配，任意层级出现 build/dist/DerivedData 都会逃过扫描，源目录内部不应借此绕过检查。
- 导入提取未带 DEBUG 等编译条件，条件分支的依赖覆盖需要补充；`layout.py:100`。
- lint/formatter 局部屏蔽尚未验证理由与登记，标准所禁止的危险并发标注、Task.detached、try?、空 catch、fatalError 等也并未全部自动检查。需明确机器覆盖与人工核对，不把 lint 绿色当作这些规则已满足。
- Package.swift 的 target dependencies、Xcode membership 和非 Swift 源码不在当前结构校验范围。layout.json 的结构、目录容量、模块拼写也缺少独立校验。
- require-production 仅证明出现至少一个生产文件，不能替代阶段构建和测试门禁；应在真实工程建立后接入 build/test。
- 冻结基线的旧记录仍写 14 篇 Markdown/11 个主题，实际评审时为 15/12，且现有检查结果缺少输入指纹。此轮新增报告后重新运行文档检查并更新记录，但“结果需绑定输入版本”仍待完善。

Claude 另提出 Identity/单文件 TextRecognition 目录可考虑合并；它明确将此归为风格偏好，不计作缺陷。用户已要求精确职责，是否合并应看真实变化原因，而非为了减少目录数字。

<a id="gates"></a>
## 四、修订落实与原建议

1. 在平台验证包开始前，优先明确 lease/视图所有权、stitching port 和恢复清理安全条件，并统一名称。
2. 平台验证包的退出条件增加：滚动焦点与暂停、SCStream 静止/idle、Chrome/飞书/明确的 Claude 客户端定向滚动、overlay 与画布映射、20,000 px 图像跨视口拖选、真实帧序列离线拼接样本。
3. 工程建立后，把实际构建测试、target 依赖核对、屏蔽理由、禁止模式检查、layout schema 和输入指纹接入门禁。
4. 继续区分编译通过、检查器自检通过与应用功能实测；本轮没有运行新应用或证明上述运行时能力。

这里的“平台验证包”是实施计划的 P0 工作包，与缺陷严重级别 P0 不同。本轮用户已授权修订 P1/P2、原会话复核后提交。设计与门禁已按下表修订；运行场景仍留在平台验证包，不能以静态修订冒充功能测试。

### 4.1 本轮修订与复核定位

状态：以下均已修订，待 Claude 在同一原生会话核对。设计变更只解决规格缺口，P0 平台场景未执行；保留 Identity/单文件 TextRecognition 组织，因其只有风格建议且与现有职责清单一致。

| 编号 | 修订结果 | 权威位置 / 检查或后续证据 |
| --- | --- | --- |
| P1-1 | awaitingTarget、穿透蒙层、非激活条、显式前台交接；运行期临时 Ctrl+Option+P，无全局裸 Esc | 长截图 §§2–3/5；A06/P0 真机验证 |
| P1-2 | FrameObservation 像素/idle/故障分开；800 ms 或 idle 后独立单帧验证，零位移和真超时不同 | 契约 §§2/4，长截图 §5；假源与平台样本待实现 |
| P1-3 | retain/owner/releaseAll、DocumentHandle/ViewToken、checkout 独立租约；纯值进度拉取预览，像素流单独处理 dropped/terminated | 契约 §§2.1/3/4，A11 生命周期观测 |
| P1-4 | Application.StitchPort 定义 begin/propose/commit/discard/preview/finalize/end；ScrollSession 持状态，UI 不跨层用 engine | 契约 §4、layout.json Ports；全分支导入与真实 target 图校验 |
| P1-5 | SettingsLoad 区分错误；默认/坏/新格式均 preserve，显式关闭动作+generation 才能删除 | 契约 §5，系统 §5；A12 故障注入待实现 |
| P1-6 | Canvas + documentView overlay + contentsRect，NSView.convert 含翻转；≤2048 tile，边缘自动滚动持续选区 | OCR §§2/4；更新探针编译，20,000 px 跨视口 P0 待实测 |
| P2-1 名称/职责 | ScreenPinMacPlatform、PinRecoveryStore、ScreenCaptureService、DocumentRenderer、CompositionRoot/Shell 统一；ImageCodec 唯一编解码，ClipboardReader/FileImageWriter、AX registry token | 契约及生成逐文件表；schema/文件清单门禁 |
| P2-2 值类型/命名 | CaptureSelection/ScrollState 关联枚举；snapshot/settings 内聚值构造；accessibility 全名，i/j 有限短名 | 契约与编码 §§2–5；真实 SwiftLint init 漏检由 SwiftSyntax 补查 |
| P2-3 产品语义 | 冻结预览确认不重采；只向下、历史先定位；Claude GUI；测量位移校准/200 ms 收敛；120 s 排除暂停/等目标 | 领域文档、范围、A01/A06–A09 |
| P2-4 恢复/复制 | current 始终保留、原子 previous、受限回退；PinRecoveryStore 唯一提交/GC owner；PNG 预编码入预算，无 TIFF 输出/懒 provider；OCR Cmd-C 统一路由 | 契约 §§5/5.1，A10/A12 |
| P2-5 构建/探针 | app 与 SwiftPM 固定 Swift 6/strict/nonisolated/关闭相关 upcoming；pointPixelScale、应用级排除、idle 和 contentsRect 探针 | package/xcode graph；更新 SDK 原始结果和 Apple 引用 |
| P2-6 路径/条件分支 | 忽略只按精确根路径；源目录内 build/dist 不逃逸；SwiftSyntax sourceAccurate 读全部条件 import | structure/layout.py、SourceAudit；负例回归 |
| P2-7 屏蔽/危险语法 | 局部单规则登记、行与全文件 hash/期限/证据；直接 unsafe/Task.detached/try?/空 catch/fatalError 拦截；语义别名由编译/人工核对 | swift/audit.py、exceptions.json、coding §9；真实 AST 回归 |
| P2-8 构建图/schema | SwiftPM dump-package、PBX 明确 membership/依赖、禁止非 Swift 源码；catalog 类型/路径/容量/拼写校验 | structure/schema.py、build/；隔离 fixture 与真实 manifest API 核验 |
| P2-9 门禁/证据 | --require-production 要求最小四模块/工程/测试且实际 swift test、Xcode build/test；无产品源码不能通过。结果含输入 SHA256/工具版本/目录拓扑 | build/production.py、quality/evidence.py；工具回归数量见当前 JSON，不是 app 测试 |

### 4.2 修订复核发现与第二次修订

原会话 R3 成功完成，耗时 341.59 s，输入 56 文件两端一致、未被 Agent 修改，无权限拒绝。[英文修订复核](assets/claude-remediation-review-en.txt)确认六项原 P1 均在设计闭环，但发现 1 项交付 P1 和 8 项 P2，已按下表修订，已续接原会话 R4，但在给出最终结论前触发额度上限；当前仍待复核。R3 未收到的 build 检查器不得标为已被它评审。

| R3 发现 | 第二次修订 / 证据 |
| --- | --- |
| P1-A build 检查器被 Git 忽略 | 产物忽略规则锚定根路径，加入 repository.py 检查维护输入必须 Git 可见；负例复现嵌套 build 被忽略，重新导入完整构建检查器 |
| P2-1 自检指纹过期 | 格式/生成变更先完成，再记录自检/SDK/文档/质量结果，最终核对每条指纹；不把旧记录重标为新输入 |
| P2-2 像素流 buffer 取消丢 lease | 每 streamEpoch 新 operation owner，接收者先 retain 到 session；stop/join 后 releaseAll(epoch) 兜底，跨暂停不累积 |
| P2-3 早到 idle 计零位移 | idle 只安排验证，至少等待投递后 200 ms 且 200 ms 收敛才可计零；P0 校准各客户端渲染 |
| P2-4 原始预览缺入口 | 删除原始帧预览承诺；begin 首帧 revision=1 立即显示，此后只拉已提交预览 |
| P2-5 冻结屏和起拖屏不一致 | 进入选择前先固定单屏，只在该屏展示蒙层；换屏取消后重发，不冻结所有屏 |
| P2-6 lint 注释未经真实工具验证 | 固定 SwiftLint 实测确认同行 ID 被误读为 rule；改为上一行 ID、下一行单规则 directive，并加真实 lint 正/负对照 |
| P2-7 状态图缺出口 | 补 awaitingTarget/preparing 取消/失败及 running/paused/finalizing 的 partial 失败出口 |
| P2-8 名称元信息残留 | 截图主题元信息统一 ScreenCaptureService |

补查构建检查器时还收紧了 SwiftPM 产品清单、target 类型、无条件并发设置/重复覆盖，以及 Xcode app/test 的 Debug/Release 有效设置，均有隔离负例；这些将在 R4 首次获得外部代码复核。

<a id="final-recheck"></a>
### 4.3 最终复核中断与当前交接

R4 已在同一 cwd/session、Claude Code 2.1.311 / claude-opus-5-5 / high / plan 启动，63 个输入逐个 hash 匹配；运行 182.90 s 后 exit 1，原生结果 is_error=true。CLI 仅返回 [会话额度上限](assets/claude-remediation-recheck-en.txt)，不是评审通过。提示重置为纽约 2026-12-10 01:20，即上海当日 14:20；时间来自 CLI 提示，不保证实际额度立即可用。受审输入保存在[本轮冻结清单](assets/claude-remediation-reviewed-baseline.json)，精确读取范围及状态在[元信息](assets/claude-review-metadata.json)。评审期间宿主/VM 文件都未变化；本节与交付状态为中断后的记录更新。

当前所有已报告 P1/P2 均已修订，本地 53 项检查器回归、质量、文档、SDK 编译通过；[干净输入副本验证](assets/clean-input-check.json)进一步确认不依赖宿主被忽略的 helper。应用仍未实现。原六项 P1 的设计闭环已由 R3 确认，但补充修订与实际 build 检查器尚未获得 R4 最终结论，不能写“全部评审通过”。原要求为复核无问题后提交；额度中断后用户进一步明确授权直接本地提交，按此新授权已以 `c34916e` 保存设计基线。最终复核状态仍为未完成，不将提交当作 Claude 通过。

恢复时仍用 native session 3d72c1f8-2bef-471d-8b09-0c81780f002b、工作区 screenpin-review-20261210-3d72c1f8、原模型/effort/plan 续核 R4 未完成部分。先确认额度恢复、原进程退出、当前输入与冻结版本的差异；交付记录变化需受控刷新，不能更换 cwd 来假装续接。当前 CLI 退出状态与全部原始事件已保留在本机 sessions。更换模型/客户端或由主会话接管评审须由用户另行决定。

<a id="coverage"></a>
## 五、实际覆盖与权限边界

Claude 最终核对了 37 文件；首轮部分文件仅通过生成区/摘要读取，补查后已补齐，AGENTS 已显式读取。运行了 cwd/Git 预检、只读文档检查及派生文件比较；未在 Linux VM 安装或运行 macOS SDK、swift-format/SwiftLint 或应用 UI。

宿主独立执行了导入文件 SHA256 对照、Claude 运行身份/共享挂载检查及 check_quality/check_docs；这些不冒充 Claude 自己执行的检查。实际 SDK/焦点/渲染行为仍无本轮实测证据。完整覆盖说明和更正均见英文 R2；会话原始事件在本机 multi-model-dev 配置旁 sessions 中保留，用于续接。

持续评审操作见[Claude 隔离评审流程](20261210-claude-review-workflow.md)。新一轮独立评审须新建最新副本；同会话续接维持原工作目录并核对材料版本。

<a id="update-log"></a>
## 六、更新记录

| 日期 | 变更摘要 | 关联模块 / 说明 |
| --- | --- | --- |
| 2026-12-10 | 保存首轮/引用补查并按用户授权修订全部 P1/P2，登记原会话复核范围 | 37 文件冻结基线；Claude Opus high；用户授权外部评审 |
