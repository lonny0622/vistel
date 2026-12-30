# 系统架构与资源所有权

| 状态 | 对应源码范围 | 创建日期 | 最后更新 |
| --- | --- | --- | --- |
| 工程已采用，实测范围见实施清单 | ScreenPinApp、ScreenPinKit 四个 targets | 2026-12-10 | 2026-12-30 |

<a id="overview"></a>
## 一、方案与边界

一次截图由系统采集生成不可变原图，进入独立文档，编辑、贴图和导出共用同一渲染链；长截图也生成相同文档。采用 [原生技术选择](../04-research/20261210-platform-selection.md#selection)，避免继续依赖闭源宿主。产品边界见 [范围](../00-product/20261210-scope.md#requirements)，公开字段和方法仅在 [契约](../03-contracts/20261210-domain-contracts.md) 定义。

应用使用[单实例锁](../../App/ScreenPin/Composition/ScreenPinApp.swift)，由 AppKit 管理窗口、画布、系统菜单和设置。无注入模块、守护进程或自动拉起循环。双击应用无活动文档时打开轻量主面板（截图模式、贴图入口、设置），已有文档则激活最近窗口；状态栏提供截图、打开剪贴板图像、设置和退出入口。设置关闭后应用继续驻留，明确退出才结束进程。

<a id="modules"></a>
## 二、模块及依赖

```mermaid
flowchart TD
    Shell["CompositionRoot/Shell / AppKit 与设置"] --> Sessions["SessionCoordinator / WindowCoordinator"]
    Sessions --> Docs["DocumentStore / CommandHistory"]
    Sessions --> Capture["ScreenCaptureService / ScrollSession"]
    Sessions --> OCR["OCRCoordinator / Live Text"]
    Docs --> Render["ImagePipeline / DocumentRenderer"]
    Capture --> Platform["ScreenPinMacPlatform / 系统适配"]
    OCR --> Platform
    Render --> Core["ScreenPinCore / 几何与文档模型"]
    Docs --> Core
    Capture --> Core
    Docs --> Disk["PinRecoveryStore / JSON 与 PNG"]
```

| 模块 | 职责与状态所有者 | 执行与依赖限制 |
| --- | --- | --- |
| CompositionRoot/Shell | 菜单、热键、设置主面板；不拥有图片像素 | MainActor；通过 Coordinator 发起动作 |
| SessionCoordinator | 同时最多一个截图或长截图会话；捕获 generation、取消任务、权限变化 | MainActor；贴图可以多张，不能互相抢会话 |
| WindowCoordinator | 每个会话/文档窗口及临时浮层注册、焦点和关闭 | MainActor；所有窗口创建必须登记 |
| DocumentStore | 文档模型、内容版本、撤销栈、持有像素引用 | 独立 actor；通过不可变快照供 UI 消费 |
| ImagePipeline | 像素句柄、解码、渲染、拼接工作缓存与预算 | 像素与预算归 ImagePipeline actor，ImageCodec actor 独立串行编码，每条管线只预留一份在途编码输出 |
| ScreenPinMacPlatform | ScreenCaptureKit、AX 动作、定向滚轮、可选的 Chrome 系统滚轮、热键、剪贴板、保存面板 | SDK 对象隔离在适配层，不进入可持久化模型 |
| OCRCoordinator | 每窗口展示状态；同一队列串行调度 VisionKit 整图与 Vision 分块请求 | UI 在 MainActor；识别任务异步，结果检查 revision |
| PinRecoveryStore | 设置、可选恢复清单、图片写入、schema 迁移与回收 | 唯一恢复区域串行 actor；BlobStore/AtomicFileWriter 不另设队列，原子落盘 |

具体编译边界与逐文件责任以源码组织规范为准。Xcode app 负责组合和展示，本地 ScreenPinKit 分 Core、Application、Imaging、MacPlatform 四个 targets，业务调用外部能力经 Application 定义的 ports。 [源码组织规范](20261210-source-layout.md#layers)

<a id="lifecycle"></a>
## 三、会话与窗口生命周期

统一截图由 SessionCoordinator 在同一代次内持有 QuickCaptureSession。冻结背景只在会话内有效，锁定或调整选区时仅向 DocumentStore 交接裁图。InlineEditor 复用 EditorContentView，在目标屏内定位画布、悬浮栏和参数面板。重选或取消会关闭临时编辑视图。转贴图时先获取同文档的新 view，独立贴图不随截图会话结束。滚动子会话使用独立令牌，隐藏短图，完成时转移首屏标注，放弃退回短图。普通失焦时，已编辑或已完成长截图的可见窗口脱离会话，沿用原文档、画布和视图令牌，移除冻结背景和浮栏。随后取消会话并释放桌面图。锁屏、显示器变化和主动取消直接走清理路径。就地编辑期间保留这一会话，不能再次启动截图。

独立编辑窗口路径的采集会话状态为 `idle → selecting → capturing → ended`；文档视图另有 `editing ↔ pinned → closed` 状态，不占用采集会话。进入长截图先冻结选择，走 `preparing → awaitingTarget → running/paused → finalizing → finished`。最终图片交给 DocumentStore 后，长截图会话结束，结果继续在普通编辑器或贴图显示；不保留采集线程和滚动任务。静态截图也先把像素租约交给 DocumentStore，成功登记 document 所有者的编辑窗口后才结束采集会话；失败释放租约并留在可重试选择状态。endSession 只关闭 session 所有者窗口，不能顺带关闭已接收结果的 document 窗口，因此用户能保留旧图并再次截图。

每次发起操作创建唯一 SessionID 和 generation。WindowCoordinator 持有强引用的窗口登记表，子项包含选择蒙层、尺寸标签、工具栏、放大镜、滚动控制与预览。完成、Esc、权限撤回、锁屏、显示器拔出、应用退出都走同一个幂等 `endSession`：先使 generation 失效，再取消任务、停止 SCStream/输入、撤销局部事件监听和跟踪区、退出该会话所拥有的 OCR、恢复光标，最后关闭登记的会话窗口并清空引用。异步晚到结果必须释放，不得重开窗口。

框选和就地编辑复用同一窗口，登记所有者从会话变为文档。按 Esc 直接退出截图，文字输入时优先处理输入法与文本编辑。点击关闭默认需确认，可以关闭提示。长截图运行和暂停期间均可用 Esc 结束整次截图。主编辑器或贴图只有显式关闭才释放文档视图，ViewToken 计数归零关闭 document owner；独立 checkout 的 operation/view 租约不被误回收。捕获过滤器排除 ScreenPin 整个应用，包含捕获后新创建的预览与控制窗，避免预览被递归采进画面。

状态栏不设置 AppKit 的多行原生 tooltip；功能通过菜单呈现。工具栏提示采用视图内提示层，离开即消失、持续悬停最多 5 秒；菜单 tracking 和模态面板期间不创建全局提示窗。尺寸标签和放大镜附属选择蒙层，不做无所有者顶层面板。选字与长截图模式不展示放大镜。失去应用焦点不销毁贴图，但隐藏瞬时提示；截图会话遭 Space 切换或锁屏暂停/取消，不能继续自动输入。

<a id="concurrency"></a>
## 四、版本、并发与资源预算

每份文档的 contentRevision 在提交编辑、撤销和重做后单调递增；viewportRevision 单独记录缩放、平移和窗口布局。识别与渲染任务带 DocumentID、contentRevision、generation，匹配后才能发布。采集 generation 由 SessionCoordinator 分配；文档选字 generation 由 OCRCoordinator 按 DocumentID 独立分配，结束另一个采集会话不使现有贴图 OCR 失效。一个窗口不能同时处于标注拖动、裁剪和选字模式；模式切换先提交或取消当前临时手势。

工作区观察器停止时注销通知并使旧回调失效。若未显式停止，析构时仍在主 actor 清理订阅。

图片按句柄共享，不随窗口或撤销步骤复制全幅 RGBA。基础图、文档命令和持久化图片是不同所有权，close 只解除引用。内存、像素和任务上限统一见 [契约的限制](../03-contracts/20261210-domain-contracts.md#limits)。预算不够时先回收缩略缓存，再暂停长截图；不覆盖最后一个可用结果。长图第一版使用有上限的连续像素缓存，连续原图之上的可见区域展示 tile 仍遵循统一渲染；未来若改原图存储分块，须另证输出、OCR 和 Undo 行为一致，不能称为无限长图。

<a id="persistence"></a>
## 五、设置与可选贴图恢复

恢复开关 `restorePinsOnLaunch` 默认 false。关闭时设置照常保存，截图、贴图原图和命令不写恢复区；正常退出或崩溃后的重启不自动恢复这些图。用户手动保存的图片始终在其选择的路径保留。

开启后，只有贴图加入恢复集合；普通截图编辑窗口和未完成长截图不自动保存。第一次开启立即异步保存当前贴图快照，成功前显示“正在保存恢复状态”，失败保留窗口并明确提示。修改后 500 ms 防抖保存。替换保存任务、切换设置或退出时，取消旧任务并等它结束。正常退出时先等待设置变更与已排队的贴图编辑，再按需保存最终快照。整个收尾共用 2 s 时限，超时取消，保留上次提交。崩溃可能损失最近一次尚未提交的编辑，不宣称零丢失。

存储根位于用户 Application Support 下最终 bundle ID 对应目录，Cache 仅存可重建缩略图。编码由 ImageCodec 唯一实现并在提交锁外完成。临时文件写入并校验 PNG blob，再原子替换 JSON 清单；备份通过复制旧 current 后原子替换 previous，不先移走 current。current 丢失/损坏时读已验证 previous，未知 schema 则保护数据。清单引用不可变 blob；不能先清除旧 blob 再更新清单。启动验证 schema、大小与校验和，坏条目隔离并提示，其余继续恢复。新版未知 schema 保持原文件、停用恢复，不能自动降级重写。恢复窗口需映射当前显示器，将离线显示器上的图移动到主屏可见范围。

主动关闭某张贴图从集合删除；开关从 true 改 false 时先持久化带 generation 的用户删除请求，再凭匹配授权清理本应用恢复清单及不再引用的 blob，清理失败下次再试，不影响当前窗口、系统剪贴板或手动导出文件。默认关闭或设置 missing/corrupt/incompatible 时不清理恢复区；仅由有效的用户删除请求授权清理，不能从默认 false 推导授权。blob 清理必须在串行队列、基于当前及上一份有效清单引用集执行，避免中断导致原图丢失。schema 与字段见 [持久化契约](../03-contracts/20261210-domain-contracts.md#storage)。

<a id="distribution"></a>
## 六、权限、发布与共存

录屏权限控制屏幕采集，辅助功能控制窗口定位和自动滚动；未允许辅助功能可手动滚动，但仍需录屏。OCR 读取已有图像、基础标注、贴图、复制和导入剪贴板不要求这两项。应用读取设置后注册截图快捷键，默认 F1，录入新组合只接收设置页局部按键。长截图运行时通过 `RegisterEventHotKey` 临时注册 Control+Option+P，冲突时提示使用暂停按钮。暂停或结束即注销。长截图期间临时注册 Esc 并观察按键按下和主动滚轮事件，其他键用于暂停，不读取所输入的文字，结束时清理。

长截图控制条只保存本次选择。平台层负责核对目标和投递权限，默认路径不发送全局事件。仅用户明确勾选 [Chrome 兼容模式](../02-domains/20261210-scroll-capture.md#target)后才可向当前指针位置投递系统滚轮。驱动调用成功后仍须由采集帧确认实际位移。

建议直接分发 Developer ID 签名、Hardened Runtime、notarization 的 app/DMG；不启用 App Sandbox 作为首版分发策略，以降低跨应用自动滚动接入复杂度。签名权限最小化，不使用注入或 JIT entitlement。最终 bundle ID 和签名团队需在首次安装前固定；稳定签名有助系统识别同一应用，不能承诺从不再次要求授权。新电脑仍要本人授予系统权限。

旧 SnipasteEnhanced 保持独立目录、数据、快捷键和安装产物，不迁移激活或私有贴图格式。开发版本用独立身份，不替换已授权的发行 app；开始真实截图前检测热键冲突，由用户选择停用一方。回退是退出新应用并启动旧应用，不涉及旧工程重签名。未知新版恢复 schema 不在旧版本重写。

<a id="update-log"></a>
## 七、更新记录

| 日期 | 变更摘要 | 关联模块 / 说明 |
| --- | --- | --- |
| 2026-12-30 | 区分图像仓库和编码执行路径，补充通知析构清理 | P7-02 |
| 2026-12-30 | 补充普通失焦时文档归属和退出时的保存顺序 | R08、R09 |
| 2026-12-29 | 调整截图快捷键注册和退出生命周期 | Shell、QuickCaptureSession |
| 2026-12-28 | 区分就地编辑会话与独立文档，明确滚动和贴图交接 | P7-01 |
| 2026-12-28 | 同步单实例、AppKit、临时暂停键与滚动投递职责 | ScreenPinApp、ScreenPinMacPlatform |
| 2026-12-10 | 创建五模块设计，并按 Claude 修正 owner/token、焦点、捕获排除和恢复删除授权 | R01—R10；独立重写设计 |
