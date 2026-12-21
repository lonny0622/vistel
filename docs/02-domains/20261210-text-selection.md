# OCR 识别与跨行选字

| 状态 | 对应源码范围 | 创建日期 | 最后更新 |
| --- | --- | --- | --- |
| P4 识别队列和本地分析适配已接入 | OCRCoordinator、ImageAnalyzer、Vision 分块、选字视图 | 2026-12-10 | 2026-12-21 |

<a id="overview"></a>
## 一、识别对象与技术路线

用户需要在截图或贴图上像 PDF 一样选中文字，复制后保持界面并继续其他操作。ImagePipeline 提供与当前可见内容一致的本地扁平图像。短图可走 VisionKit ImageAnalyzer 和 ImageAnalysisOverlayView。长图采用本地 Vision 分块识别，在统一原图坐标中合并结果并由应用维护连续选区。用户仍使用同一个 OCR 入口。 [选型研究](../04-research/20261210-platform-selection.md#selection)

开发版限制短图最长边 4096 px、最多 1200 万像素，尝试 VisionKit 前检查 ImageAnalyzer.isSupported。遇到平台不支持、尺寸限制或整图未检出文字时，可交给 Vision 路线继续分析。两条路线均无结果时按对应空图或失败状态处理，保持普通编辑入口。第一版平台能力仍须在 P4/P7 核实。

<a id="interaction"></a>
## 二、模式、选区与复制

点击唯一 OCR 工具栏图标进入选字：结束正在进行的标注手势、隐藏截图放大镜、禁用绘图命中，显示识别进度。只配置 `.text` 分析和 `.textSelection` 交互；系统附加 Live Text/quick action 按钮设为隐藏，避免两个 OCR 入口。图像中识别到文字的命中区域显示 I-beam，非文字区恢复普通光标；鼠标离开/退出模式恢复此前光标，不强制覆盖别的应用。

画布使用 CanvasView + NSScrollView/NSClipView。VisionKit 路线将 overlay 加入完整 documentView，通过 delegate.contentsRect(for:) 返回分析图像在 overlay bounds 中的归一化内容矩形。图像矩形由 NSView.convert 转入 overlay 坐标，再按 bounds 归一化。两条路线共用 CanvasTransform 的裁剪、缩放、平移和命中映射。VisionKit 在布局变化时调用 setContentsRectNeedsUpdate；分块路线使用原图行和字符位置绘制高亮。Cmd-A 选择当前分析结果中的全部可选文字。Cmd-C 与菜单 Copy 由 TextSelectionCommands 读取当前选择模型的 `selectedText`，并调用统一 ClipboardWriter.writeText。空选区维持原剪贴板内容。

复制成功后窗口、模式和文本选区均保留，可以继续选字或改回标注。右键文字菜单以系统选字菜单为主，自定义项不重复 OCR 入口；图片动作另设“复制图片”“复制并关闭图片”避免歧义。退出选字清理 selection 与 cursor rect，但不销毁文档。Esc 先取消当前文本选择，再退出选字；普通截图的下一次 Esc 按会话取消规则处理。

<a id="versioning"></a>
## 三、图像版本、坐标与任务

OCR 输入是 current crop 和全部已提交编辑的扁平结果，防止识别出已被马赛克处理的底图文字。分析快照带 DocumentID、contentRevision、generation、分析像素尺寸和到文档的变换，overlay 绑定同一版本。显示缩放不触发重新识别，只更新映射；crop、文字、马赛克、撤销等内容变化使结果失效。

离开 OCR 或更换内容时取消任务、清空选区和分析结果；晚到结果仅在三个标识均匹配时发布。统一队列安排两条识别路线，每次最多一个底层请求，分块逐块处理并及时释放临时像素。当前窗口任务优先，切换窗口取消旧等待项。缓存最多保留当前活跃分析及一份最近结果，图片和分析引用均服从资源预算，关闭最后视图立即释放。

超时由协调器在 10 s 后将 UI 恢复为可取消的失败状态；SDK 底层可能不立即停止，晚到结果必须丢弃，下一请求不能无限排队：底层未结束时返回 busy，仍可退出/编辑，不通过另建 analyzer 绕过并发限制。失败提示重试，保持原图与其他编辑可用。无文字是正常结果，不作为系统权限错误。

<a id="long-image"></a>
## 四、长图与跨行边界

P0-04 在本机观察到 VisionKit 拒绝 16,384 px 和 8,192 px 的分析输入。两张长图的整图分析及降采样到 4,096 px 后都没有文本，930 px 对照裁切可识别。长图按原像素抽取最多 3584×1024 的核心区，左右各留 128 px、上下各留 120 px 重叠边距并夹到图像范围，将 Vision 返回的行与字符矩形映射到原图坐标。用分块核心区的行中心归属消除重叠重复，再按阅读顺序建立整图索引。单次识别的像素上限和临时缓冲继续受[契约](../03-contracts/20261210-domain-contracts.md#limits)限制。 [P0-04 实验和限制](../06-delivery/20261210-implementation-validation.md#p0-04-evidence)

Canvas 不将整个长图上传到单个 layer。ImagePipeline 根据可见源 rect 生成最长边 2048 px 的展示 tile，缓存受总预算约束；缩放先用缩略图再替换可见 tile，导出仍用原图。展示分块不拆 OCR 的逻辑选择范围。

拖选到 viewport 上下边缘 24 point 时，CanvasEventRouter 以受限 display timer 平移 clip view（初始上限 600 point/s），保持同次选区并更新 contentsRect；松手/退出/关窗立即停止。P0 需验证系统 overlay 与该事件/滚动布局协作，若不能保持跨视口选区则重评接入，不能用只识别一屏冒充完成。

识别分块只用于求文字位置，选择范围属于整张图并保留同一锚点。VisionKit 短图路径使用系统阅读顺序；长图路径使用合并后的行和字符索引。P0-04 在自造 7,600 px、20,000 px 英文单栏样例上验证了跨三个视口同次拖选与复制。P4 仍需验证中英混排、细字、行内字符边界、复杂布局和性能，并报告识别局限。单屏识别或全文复制无法满足长图选字验收。

<a id="errors"></a>
## 五、失败与信息边界

识别空结果显示“未识别到文字”；不支持、超时、内容已更新和资源不足采用契约对应错误，只有明确的 SDK/权限失败才显示相关原因。OCR 不能要求录屏或辅助功能来读取已有图像。导入/截图的原始内容只保存在当前文档和用户开启的恢复区域；分析缓存不持久化，应用日志不写识别正文或剪贴板内容。

<a id="update-log"></a>
## 六、更新记录

| 日期 | 变更摘要 | 关联模块 / 说明 |
| --- | --- | --- |
| 2026-12-21 | 记录双路径调度、图像限制与分块重叠 | P4-01 |
| 2026-12-10 | 明确画布映射和统一复制路由；依据 P0-04 实测确定长图分块识别及连续选区路线 | R04、R05；VisionKit 短图映射、Vision 长图识别 |
