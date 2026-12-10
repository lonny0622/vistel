# OCR 识别与跨行选字

| 状态 | 对应源码范围 | 创建日期 | 最后更新 |
| --- | --- | --- | --- |
| 设计稿，交互和长图边界待验证 | OCRCoordinator、ImageAnalyzer、ImageAnalysisOverlayView | 2026-12-10 | 2026-12-10 |

<a id="overview"></a>
## 一、识别对象与技术路线

用户需要在截图或贴图上像 PDF 一样选中文字，复制后保持界面并继续其他操作。使用本地 VisionKit ImageAnalyzer 和 macOS ImageAnalysisOverlayView 实现系统选字，ImagePipeline 提供与当前可见内容一致的扁平图像。官方依据和候选比较见 [选型研究](../04-research/20261210-platform-selection.md#selection)。不上传图像，不依赖会员或网络服务。

运行时先检查 ImageAnalyzer.isSupported。不可用则显示清楚原因并保持普通编辑；不得把只支持复制全文的替代实现算作 R04 已完成。第一版平台基线为设计建议，具体设备必须在验收中核实。

<a id="interaction"></a>
## 二、模式、选区与复制

点击唯一 OCR 工具栏图标进入选字：结束正在进行的标注手势、隐藏截图放大镜、禁用绘图命中，显示识别进度。只配置 `.text` 分析和 `.textSelection` 交互；系统附加 Live Text/quick action 按钮设为隐藏，避免两个 OCR 入口。图像中识别到文字的命中区域显示 I-beam，非文字区恢复普通光标；鼠标离开/退出模式恢复此前光标，不强制覆盖别的应用。

画布使用 CanvasView + NSScrollView/NSClipView，LiveTextController 将 overlay 加入画布容器，通过 delegate.contentsRect(for:) 返回分析图像在 overlay bounds 中的归一化内容矩形。overlay 覆盖完整 documentView，图像矩形先由 NSView.convert 转入 overlay 坐标，含翻转处理，再按 bounds 归一化；裁剪/缩放/viewport 共享 CanvasTransform。CanvasTransform 统一映射 sourceCrop，缩放/平移/布局变化调用 setContentsRectNeedsUpdate；不再假设存在 NSImageView/trackingImageView。文本选择和窗口拖动通过模式区分。允许从行中拖到下一行/多行，Cmd-A 在选字模式选择当前分析图像内全部可选文字，Cmd-C 及“复制所选文字”由 app TextSelectionCommands 在窗口命令分派前接管，仅取 selectedText，调用统一 ClipboardWriter.writeText；overlay 菜单 Copy selector 也接入同一路由，避免绕过 clipboardFailed。空选区时不自动复制全文，也不清空剪贴板。

复制成功后窗口、模式和文本选区均保留，可以继续选字或改回标注。右键文字菜单以系统选字菜单为主，自定义项不重复 OCR 入口；图片动作另设“复制图片”“复制并关闭图片”避免歧义。退出选字清理 selection 与 cursor rect，但不销毁文档。Esc 先取消当前文本选择，再退出选字；普通截图的下一次 Esc 按会话取消规则处理。

<a id="versioning"></a>
## 三、图像版本、坐标与任务

OCR 输入是 current crop 和全部已提交编辑的扁平结果，防止识别出已被马赛克处理的底图文字。分析快照带 DocumentID、contentRevision、generation、分析像素尺寸和到文档的变换，overlay 绑定同一版本。显示缩放不触发重新识别，只更新映射；crop、文字、马赛克、撤销等内容变化使结果失效。

离开 OCR 或更换内容时取消任务、清空 overlay；晚到结果仅在三个标识均匹配时发布。共享一个 ImageAnalyzer，应用内最多一个分析请求运行；当前窗口任务优先，切换窗口取消旧等待项。缓存最多保留当前活跃分析及一份最近结果，图片和分析引用均服从资源预算，关闭最后视图立即释放。

超时由协调器在 10 s 后将 UI 恢复为可取消的失败状态；SDK 底层可能不立即停止，晚到结果必须丢弃，下一请求不能无限排队：底层未结束时返回 busy，仍可退出/编辑，不通过另建 analyzer 绕过并发限制。失败提示重试，保持原图与其他编辑可用。无文字是正常结果，不作为系统权限错误。

<a id="long-image"></a>
## 四、长图与跨行边界

首版统一对整张渲染结果分析，分析输入超过 12 Mpx 时等比例缩小，且最长边不超过 16,384 px。这是内存保护建议值，非 Apple 声称的识别上限；映射记录实际缩放，显示选择仍对齐原图。开始前若缩小会使估计文字高度小于 10 px，提示“长图文字较小，建议先裁剪后识别”，用户仍可尝试或取消，不能悄悄只识别可见部分却显示全文成功。

Canvas 不将整个长图上传到单个 layer。ImagePipeline 根据可见源 rect 生成最长边 2048 px 的展示 tile，缓存受总预算约束；缩放先用缩略图再替换可见 tile，导出仍用原图。展示分块不拆 OCR 的逻辑选择范围。

拖选到 viewport 上下边缘 24 point 时，CanvasEventRouter 以受限 display timer 平移 clip view（初始上限 600 point/s），保持同次选区并更新 contentsRect；松手/退出/关窗立即停止。P0 需验证系统 overlay 与该事件/滚动布局协作，若不能保持跨视口选区则重评接入，不能用只识别一屏冒充完成。

第一版不把图切成互不相通的多个 Live Text overlay，因此不会人为引入 tile 边界阻止跨行选字。接受的代价是极长或极细字图可能识别率下降。长图跨行需求需在支持范围内测试；若 7,600 px 与 20,000 px 实际样例不能达到验收，扩展自研文字布局/选择作为独立风险工作，不能发布“已支持”但只识别一屏的功能。滚动查看长图时不改变文本顺序，文本 reading order 以 SDK 分析结果为准；复杂表格、双栏和竖排需明确记录局限。

<a id="errors"></a>
## 五、失败与信息边界

识别空结果显示“未识别到文字”；不支持、超时、内容已更新和资源不足采用契约对应错误，只有明确的 SDK/权限失败才显示相关原因。OCR 不能要求录屏或辅助功能来读取已有图像。导入/截图的原始内容只保存在当前文档和用户开启的恢复区域；分析缓存不持久化，应用日志不写识别正文或剪贴板内容。

<a id="update-log"></a>
## 六、更新记录

| 日期 | 变更摘要 | 关联模块 / 说明 |
| --- | --- | --- |
| 2026-12-10 | 明确画布映射、可见 tile、跨视口拖选与统一复制路由 | R04、R05；VisionKit 公开接口 |
