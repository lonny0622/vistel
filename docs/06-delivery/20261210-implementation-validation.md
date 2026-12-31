# 实施顺序、验收与交付状态

| 状态 | 对应源码范围 | 创建日期 | 最后更新 |
| --- | --- | --- | --- |
| P7-03 开发身份已核对，P7-01、P7-02 有待测项 | 全项目、App、Packages、research、scripts | 2026-12-10 | 2026-12-31 |

<a id="state"></a>
## 一、当前交付与下一步

当前产品、应用显示名及工程统一为 [Vistel](#p7-vistel)。更名前的验收记录保留当时的应用路径、工具参数与证据文件。

2026-12-30 的[设计稿原生界面回归](#p7-native-design)已通过。[等高列表误停修复版](#p7-equal-rows)的两组本地样例均自动滚到底并通过导出逐行校验。[长图与贴图查看改版](#p7-image-viewport)后，当前开发包已加入[贴图滚轮快捷键](#p7-pin-wheel)，并更新[悬停与手柄缩放](#p7-pin-grip)。

2026-12-29 的[交互改版](#p7-inline)已更新到原路径的签名开发包。已验证桌面框选、图上选字与换行、双击复制和贴图调节。2× 编号重复列表的连续拼接和整数角标已复验，完全重复且位移不唯一的页面仍暂停。Chrome 159 在单屏 2× 隔离样例中通过[默认自动滚动](#p7-chrome-strict)。兼容模式仍默认关闭。

设计基线建立了独立 Git、范围、架构、领域契约、[源码逐文件责任](../01-architecture/20261210-source-layout.md)和[编码规范](../05-governance/20261210-coding-standards.md)。用户确认贴图恢复默认关闭及单屏范围，并在 Claude 最终复核因额度中断后授权本地提交设计基线。当前开发包已按用户确认的 Apple Development 身份签名，名称及 bundle ID 保持不变，原包已备份。P6 可选恢复默认关闭，A12 已验证。正式安装与分发待 P7。Claude 最终复核仍待完成。

开发 checklist、依赖与各包退出条件在[第二节](#gates)，场景在[第三节](#acceptance)，完成与证据规则在[第七节](#definition-of-done)。P2-01 至 P2-05 已完成，已实测统一入口，专用三种截图仍需完整对照。用户已将 P3 剩余桌面回归标为待测，并要求继续 P4。P4-01 至 P4-04 已落地，P4-05 前台拖选和通用剪贴板实测通过，[同倍率跨屏选字](#p7-dual)已由用户复验，混合倍率待测。P5-01、P5-03 至 P5-06、P5-08 已通过，Chrome [兼容模式](#p7-chrome-compatibility)、默认回退、[实体滚轮](#p7-physical-wheel)和 A09 已验证，[Chrome 默认自动](#p7-chrome-strict)已在 2× 样例通过。[就地 OCR 复测](#p7-input-performance)显示本机样例驻留波动减小，跨设备和冷启动仍需跟进。 [通用剪贴板复验](#p4-general)

[飞书长截图](#p7-dual)手动拼接、窄选区自动滚动及暂停恢复通过，Claude 图形客户端待测，纳入 P5-07 和 P7-01。P1-06 延期的[真实锁屏与解锁](#p7-dual)已完成一次桌面回归。 [P2 出口证据](#p2-exit-evidence) · [客户端证据](#p0-05-evidence) · [生命周期基线](#p1-06-evidence)

<a id="gates"></a>
## 二、开发计划与执行 checklist

### 2.1 顺序、依赖与当前基线

本节是开发进度与任务勾选的唯一权威；第三节 A01—A14 是验收场景权威，领域文档和契约不再复制任务状态。P0—P7 表示工作包顺序，与评审发现的 P0/P1/P2 严重程度无关。P1 使用 P0 已验证的采集及生命周期路径；目标客户端的延期决定见 [P0-05](#p0-05-evidence)。

基线提交为 `c34916e`。该提交保存设计、规范和工具，不能视为功能完成。用户已明确授权在 Claude 额度中断后直接提交；外部最终复核仍待续接，详见[评审交接](20261210-claude-design-review.md#final-recheck)。该待办不阻止 P0 可行性探索，后续公共契约定稿时需一并回看，不能写成“Claude 已全部通过”。

- [x] D0-01：独立 Git 基线已提交，旧工程和已安装应用未改动。
- [x] D0-02：设计、目录职责、编码/文档规则和可执行检查器已建立；当前证据见[已执行检查](#results)。
- [ ] D0-03：按评审交接恢复原 Claude 会话，或由用户另行指定独立复核，完成补充修订/构建检查器的最终复核，登记新发现或无遗留发现的实际结论。

| 工作包 | 依赖与主要产物 | 退出条件 / 验收落点 | 当前状态 |
| --- | --- | --- | --- |
| P0 平台风险验证 | 设计基线；自造内容的采集/焦点/Live Text/滚动实验与兼容记录 | 核心路径有真机证据；失败形成明确替代方案与规格修订 | P0-01 至 P0-04 和 P0-06 完成；P0-05 客户端完整回归转 P5-07 |
| P1 工程与生命周期 | P0 可用路径；真实 app/四个 package targets、最小图片/文档骨架、窗口清理与测试 | `--require-production` 真构建/测试通过；最小窗口闭环无残留 | P1-01 至 P1-05 通过，P1-06 实际锁屏后可再次截图，内部资源终止仍需核对 |
| P2 三种截图与文档输出 | P1；冻结采集、坐标、文档历史、统一渲染/编码/输出 | A01、A10、A13 中相关路径通过，选区外像素不进入源文档 | P2-01 至 P2-05 通过，A01 双屏 1× 已测，不可见窗口误吸附已修复并复验 |
| P3 完整工具栏与贴图 | P2；全部基础工具、共享 Canvas、贴图与裁剪 | A02、A03、A10、A11 相关路径通过，R02/R03/R10 完整 | P3-01 至 P3-06 已通过，P3-07 宿主回归通过，桌面部分通过 |
| P4 OCR 选字 | P2 的版本/渲染和 P3 的 Canvas/贴图；单入口 Live Text | A04、A05 通过，复制后可继续操作，R04/R05 完整 | P4-01 至 P4-04 已通过，P4-05 单屏与通用剪贴板通过，1× 双屏短图已测，混合倍率待测 |
| P5 长截图产品化 | P0 风险证据与 P2/P3 的输出/Canvas；状态机、驱动、事务拼接与预览 | A06—A10 及相关 A11/A13 通过，兼容范围与回退结果明确 | P5-01、P5-03 至 P5-06、P5-08 已通过，Chrome [兼容模式](#p7-chrome-compatibility)、默认回退及 A09 实测通过，仍有待测交互 |
| P6 可选恢复 | P3 稳定文档/视图模型；设置、blob、原子清单与清理 | A12 故障注入和相关 A13 通过，默认关闭及保护旧数据成立 | P6-01 至 P6-05 通过，A12 与恢复相关 A13 已核验 |
| P7 回归与分发 | P0—P6；全量验收、稳定签名、公证、安装与回退 | A01—A14、性能/资源检查和发布完成条件全部满足 | P7-01 部分通过，P7-02 本机部分通过，P7-03 已核对开发身份，正式发行证书暂缓 |

默认按 P0 → P1 → P2 → P3 → P4 → P5 → P6 → P7 推进。P3 稳定后，P4/P5/P6 的独立工作可分支进行，但共享契约变更须先落回主线；每次只验收一个明确增量，阶段演示不称为完整产品发布。

当前不承诺日历交期。P0 记录实际投入、失败重试、设备和目标客户端版本，再估算各包实现/集成/真机测试/发布的工时区间。估算包含完整工具栏与异常路径，不以 AI 生成速度代替实际交互验证。若关键平台路径失败，先修订方案和依赖，不带着未说明的假设继续批量开发。

### 2.2 P0：先验证不可绕过的平台风险

入口：范围、领域契约和自造测试素材准备齐全。产物位于 `research/probes` 的已登记实验和本机证据目录，不将 throwaway app 直接搬成生产基础；新增路径先同步源码组织清单。

- [x] P0-01：用独立开发身份建立最小可运行实验，核对录屏/辅助功能实际状态；验证单屏及不同 DPI 的捕获像素、应用级排除、冻结时刻和 sourceRect。见[实验与证据](#p0-01-evidence)。
- [x] P0-02：验证 awaitingTarget、非激活控制条、蒙层穿透、目标前台交接及临时暂停热键；焦点切换/暂停后无下一次自动输入。见[实验与证据](#p0-02-evidence)。
- [x] P0-03：用可控滚动页区分 pixels/idle/真正中断，验证投递后 settle 下限、独立单帧验证与到底证据；保存可复现的真实帧序列。见[实验与证据](#p0-03-evidence)。
- [x] P0-04：验证 Canvas/documentView 的 Live Text contentsRect、7,600/20,000 px 图缩放和平移。对受限的整图 VisionKit 路线验证替代路径，保留跨三个 viewport 同次拖选和 Cmd-C 后选区及界面。见[实验与证据](#p0-04-evidence)。
- [ ] P0-05：已记录 Chrome 自动驱动、手动回退、虚拟列表与未加载历史的边界。已登记[飞书和 Claude 图形客户端的标识与版本](#p7-dual)，飞书窄选区自动已测，Claude 自动与手动待测，随 P5-07 延至 P7-01 补验。见[客户端兼容记录](#p0-05-evidence)。
- [x] P0-06：汇总已验证的 API、实际试验时间、平台限制、替代路径和相应 R/A 验收。见[风险总结](#p0-06-evidence)和[区间估算](#release)。

完成条件：以上每项有步骤、实际环境、观察与原始证据；仅 type-check 不可勾选。整图 VisionKit 路线无法满足长图时，需要实测替代路线，仍须保留跨视口持续选择和复制后界面的要求。自动滚动只能回退手动时记录该客户端自动路径受限。P0 只产生研究包和实验材料。

<a id="p0-01-evidence"></a>
#### 2.2.1 P0-01 单屏采集实验与证据

[实验入口](../../research/probes/CaptureProbe.swift)和[构建脚本](../../research/probes/build_capture_probe.py)生成两个独立研究包，探针固定为 `CaptureProbe.app` / `local.vistel.research.capture`，色块窗口固定为 `CaptureFixture.app` / `local.vistel.research.capture-fixture`。包和原始日志放在忽略目录 `local-results/p0-01/`。探针输出权限状态、几何、像素尺寸和断言结果，屏幕图像只在进程内存中检查。

2026-12-10 的[权限授予前记录](assets/p0-01-preflight-result.json)覆盖构建、签名校验、权限不足时拒绝采集，以及 2×2 自造图像素采样。用户授权后复用原包，录屏与辅助功能状态均为 true。在同一台 1920×1080 point 显示器上，2× 和 1× 分别取得 3840×2160 px 和 1920×1080 px 全屏图像，偏移 `sourceRect` 分别取得 2188×1338 px 和 1094×669 px。两次均验证先后创建的探针窗口被排除，切换色块后冻结图保持原样。1× 测试结束后独立确认已恢复原 2× 模式。 [2× 采集结果](assets/p0-01-2x-capture-result.json) · [1× 采集结果和恢复检查](assets/p0-01-1x-capture-result.json)

SwiftLint 0.65.1 经固定 SHA256 校验后写入项目本地工具目录。默认质量检查零错误，保留 `CaptureProbeRun.run()` 的 47 行函数长度警告。该函数按运行时间顺序持有和清理实验窗口，并比较冻结帧与后续采集，集中保留实测顺序便于复查。警告低于 60 行阻断阈值。P0-01 对应 R01 / A01 的采集风险及 A13 的权限边界，A01 的双屏排列与跨屏窗口场景仍待产品验证。

后续重建使用 `python3 research/probes/build_capture_probe.py`，从 `local-results/p0-01/signing-identity` 读取固定的证书指纹，使用当前钥匙串中对应的签名身份。换机时为该本地文件登记本人可用的代码签名证书指纹。新包使用相同名称和 bundle ID。P0-01 使用的早期 ad hoc 实验包已按记录的指纹保存在本机 `local-results/p0-01/verified-original/`。

在登录桌面上用已授权的现有研究包复验。P0-01 的采集需要录屏权限，辅助功能状态只记录。先查询权限和当前显示器 ID。

本机显示器 2 在相同 1920×1080 point、160 Hz 条件下枚举出 1× 和 2× 两种原生模式。可用同一显示器分别核对两个像素倍率，并在测试进程结束后恢复原模式。该方式覆盖 P0-01 的像素倍率比较，A01 的双屏排列与跨屏窗口场景仍需独立验证。

```sh
probe="$PWD/local-results/p0-01"
run=$(mktemp -d "$probe/run.XXXXXX")
open -g -n --stdout "$run/status.log" --stderr "$run/status.stderr" \
  "$probe/CaptureProbe.app" --args --status
```

对每个显示器使用独立日志，将 `display_id` 设为同一桌面会话中刚查询到的 ID。探针在所选屏临时显示自造色块，完成或失败后关闭。用未排除对照确认早、晚两个标记可见，再核对应用排除、色块切换前后的冻结图与新图，以及偏移 `sourceRect` 的输出尺寸和九个采样点。每次记录显示器位置及实际比例，保留完整日志和失败结果。各显示器出现 `capture_probe=passed` 后，按本章退出条件和[验收完成定义](#definition-of-done)复核。

```sh
open -g -n --stdout "$run/capture-$display_id.log" --stderr "$run/capture-$display_id.stderr" \
  "$probe/CaptureProbe.app" --args --capture "$display_id"
```

<a id="p0-02-evidence"></a>
#### 2.2.2 P0-02 目标交接与暂停实验

[焦点探针](../../research/probes/FocusProbe.swift)复用同名 `CaptureProbe.app` 和独立的 `CaptureFixture.app`。启动检查确认缺少录屏和辅助功能权限时拒绝启动样例。用户授权后，首轮等待约 180 秒后自动结束，样例无滚轮记录，探针投递计数为零。 [授权前启动检查](assets/p0-02-preflight-result.json) · [等待状态实测](assets/p0-02-awaiting-target-result.json)

最终桌面集成测试记录等待期间零自动输入，滚轮穿透后样例偏移由 0 变为 160 pt。控制条点击时保持样例前台，控制条未成为 key window；取得首帧后由辅助功能驱动滚动。热键暂停后投递计数保持为 1。恢复后样例再次移动，切换到第二个自造样例后保持为 2，第二个样例收到零滚轮事件。热键在运行时注册，暂停后注销。此前样例未响应定向 CGEvent，锁屏下的试验入口拒绝输入。 [最终交互日志与失败记录](assets/p0-02-desktop-trial-result.json)

质量检查零错误。保留研究探针的三条长度警告：`CaptureProbeRun.run()` 保留顺序采集步骤，`FocusProbeWindows.init` 集中装配两个实验窗口，`FocusProbe` 集中管理同一会话的目标、热键、计时器和退出。三者均在阻断阈值内，生产实现采用相应模块职责并重新核验。

授权后，在独立滚动样例和橙色选区框上核对以下路径。探针只对其启动并确认处于前台的样例进程定向投递滚动，自动步数受限。结束实验时清理计时器和热键。

```sh
mkdir -p local-results/p0-02
run=$(mktemp -d "$PWD/local-results/p0-02/run.XXXXXX")
open -g -n --stdout "$run/probe.log" --stderr "$run/probe.stderr" \
  "$PWD/local-results/p0-01/CaptureProbe.app" --args --focus "$run"
```

在已解锁且可专供测试的登录桌面上，可以把入口参数 `--focus` 改为 `--focus-desktop-trial`。该入口先核对目标和点击位置，在两个自造样例上完成同一组交互，并在结束时恢复原指针位置和前台应用。

1. 在等待状态点击样例并滚动橙框内的文本。比较样例实际位移与探针 `posted=0`。
2. 样例保持前台时点击控制条「开始 / 恢复」。记录控制条未成为 key window，首帧到达后才出现样例自动滚动。
3. 自动滚动期间按 `Ctrl+Option+P`，等至少三秒。记录热键暂停，核对暂停后的投递计数和样例日志。
4. 样例回到前台后恢复，确认发生下一次自动滚动，再切到另一应用并等至少三秒。记录失焦暂停及投递计数，最后点击「结束实验」。

<a id="p0-03-evidence"></a>
#### 2.2.3 P0-03 实际帧流、独立复核与到底

[帧流探针](../../research/probes/ScrollEvidenceProbe.swift)对独立自造滚动页分别使用仅包含样例窗口的显示器帧流和窗口型帧流。两路均保存实际像素变化和独立单帧，并拒绝初始静止时的到底判断。显示器帧流观察到原生 `idle`，五次独立复核在投递后 246–403 ms 完成，主体稳定 205–366 ms。该窗口型帧流在静止时仍收到内容相同的 `complete`，观察期未收到 `idle`；无新内容的回退触发五次独立复核，投递后 858–970 ms 完成。两路均验证 AX 最大位置配合三次独立帧内容相同。关闭窗口型目标后记录原生 `stopped` 和 `SCStreamErrorDomain -3815`，主动清理时流已停止，返回 `-3808`。 [实测日志与 18 张原始帧索引](assets/p0-03-frame-evidence-result.json)

固定签名方案和 P0-02 的权限继续可用。文档、质量与 SDK type-check 均通过，质量检查沿用 P0-02 已说明的三条研究代码长度警告。实测时间适用于本机自造窗口，目标客户端 settle、无 AX 的可能到底和产品窗体变化在 P5-07 验证。

```sh
mkdir -p local-results/p0-03
run=$(mktemp -d "$PWD/local-results/p0-03/trial.XXXXXX")
open -g -n --stdout "$run/probe.log" --stderr "$run/probe.stderr" \
  "$PWD/local-results/p0-01/CaptureProbe.app" --args --scroll-evidence "$run"
```

运行结束检查 `frame_trial=passed`、两次 `confirmed_bottom`、原生流中断及 PNG 文件清单。原始素材是自造文字窗口，PNG 留在本地忽略目录。

<a id="p0-04-evidence"></a>
#### 2.2.4 P0-04 长图识别、坐标与选字

[长图探针](../../research/probes/LiveTextEvidenceProbe.swift)构造 680×7,600 px 和 680×20,000 px 英文单栏图片。整图 VisionKit 分析为空，降到 4,096 px 后仍为空。20,000 px 样例的 16,384 px 和 8,192 px 分析副本先后被 SDK 拒绝。930 px 短图对照成功识别，在 0.72×、0.94× 缩放和两组平移下，真实 `contentsRect` 及文字命中与计算一致。 [尺寸、命中及失败记录](assets/p0-04-live-text-evidence-result.json)

替代路线从原图分块识别并合并整图选区。两张样例分别识别第 1–135 行和第 1–356 行。每张图用一次 AppKit 窗口拖选穿过三个视口，选区包含 19 个完整行号，Cmd-C 将对应 548 字符写入独立测试剪贴板并保留选区和窗口。P4 仍需验证中英混排、细字、行内字符边界、系统剪贴板和资源预算。 [跨视口与复制实测](assets/p0-04-live-text-evidence-result.json)

```sh
mkdir -p local-results/p0-04
run=$(mktemp -d "$PWD/local-results/p0-04/trial.XXXXXX")
open -n --stdout "$run/probe.log" --stderr "$run/probe.stderr" \
  "$PWD/local-results/p0-01/CaptureProbe.app" --args --live-text-evidence "$run"
```

两张自造图、日志和图像指纹保留在本机。文档、质量检查和 SDK type-check 通过。 [OCR 路线与边界](../02-domains/20261210-text-selection.md#long-image)

<a id="p0-05-evidence"></a>
#### 2.2.5 P0-05 客户端滚动兼容性

Chrome 原生客户端 `com.google.Chrome` 版本 `158.0.8127.108` 使用隔离配置启动，只打开本机回环上的自造虚拟列表。探针核对前台进程、窗口 ID 和事件命中，前后各保存一张该窗口的实际帧。样例含固定头尾及重复消息，模拟已加载的第 500–620 条历史。 [探针入口](../../research/probes/run_chrome_evidence.py) · [日志、页面状态与图像指纹](assets/p0-05-chrome-evidence-result.json)

| 目标 | 自动驱动 | 手动驱动与边界 |
| --- | --- | --- |
| Chrome `158.0.8127.108` 自造列表 | 受限。命中区域的 AX 祖先链没有暴露 `AXScrollDown`，两次定向滚轮均未进入页面，位移保持 0，随后回退手动 | 通过。探针模拟目标窗口内的手动滚轮，页面移动 280 CSS px，DOM 虚拟列表首条由 500 变为 502，最早已加载记录仍为 500 |
| 飞书聊天 macOS 客户端 | [本机复验](#p7-dual) `com.electron.lark` 147.0.7727.149，手动和自动都有增长，自动暂停后可继续 | P5-07 验证历史加载、位置跳变、重复消息、手动滚动和回退 |
| Claude macOS 图形客户端 | [本机查到](#p7-dual) `com.anthropic.claudefordesktop` 19.56994.1，交互待测 | P5-07 验证真实 GUI 的驱动、手动滚动和回退 |

Chrome 结论适用于此版本和样例。初始两次无位移按驱动受限处理，保留手动路径。自造列表遥测用于核对实际位移和已加载边界，产品像素判定、目标客户端稳定等待校准及 A06–A09 完整场景仍需验证。用户于 2026-12-10 批准将飞书、Claude 图形客户端待测项留到 P5-07，P0-05 保持未勾选，P1 可按计划开始。A07、A08 和最终发布条件继续适用。 [长截图驱动与回退](../02-domains/20261210-scroll-capture.md#target)

在已授权、可专供测试的桌面复验，参数指向本机实际 Chrome 应用包。原始日志和窗口帧写入 `local-results/p0-05/chrome-*`，`chrome_trial=passed` 表示该次实验取得自动路径和手动路径的记录。

```sh
python3 research/probes/build_capture_probe.py
python3 research/probes/run_chrome_evidence.py --chrome-app "/Applications/Google Chrome.app"
```

同一签名构建复跑 P0-03 和 P0-04 均通过。文档、质量检查和 SDK type-check 通过，质量检查仍为 P0-02 说明的三条既有研究代码长度警告。 [回归日志索引](assets/p0-05-chrome-evidence-result.json)

<a id="p0-06-evidence"></a>
#### 2.2.6 P0-06 平台风险结论与后续验证

2026-12-10 在 Apple M4、macOS 27.2.1、Xcode 27.2 上完成本轮研究。SDK 编译目标为 `arm64-apple-macos14.4`，14.4 实机兼容留到发布验证。下列结论分别使用本机实测和明确保留的待测状态。

| 平台路径 | 已验证证据和可用 API | 规格与剩余验证 |
| --- | --- | --- |
| 单屏采集、冻结与应用排除 | `SCContentFilter`、`SCStreamConfiguration.sourceRect`、`SCScreenshotManager.captureImage` 在本机 1× 和 2× 分别对照像素尺寸、排除规则和冻结时刻。 [P0-01](#p0-01-evidence) | P1 接入真实单帧采集，P2 补三种截图模式、跨屏拒绝和权限错误。R01、A01、A13。 [采集契约](../03-contracts/20261210-domain-contracts.md#capture) |
| 焦点及滚动输入 | AppKit 非激活控制条与穿透蒙层、AX 滚动条写入、Carbon 临时热键均在自造窗口验证。定向 `CGEvent.postToPid` 在该 AppKit 样例与 Chrome 样例无位移。 [P0-02](#p0-02-evidence) · [P0-05](#p0-05-evidence) | 产品只向重新核实的目标投递；两次无位移回退用户手动滚动。焦点变化和暂停均停止后续投递，保留 A06–A09、A13。R06、R08。 [驱动规则](../02-domains/20261210-scroll-capture.md#target) |
| 帧流、到底与中断 | `SCStream` 显示器帧流实测 `idle`，窗口帧流可持续返回相同 `complete`，目标关闭可报告原生中断。`SCScreenshotManager` 独立取帧配合可信 AX 最大位置确认到底。 [P0-03](#p0-03-evidence) | 两类流保留独立取帧回退。Chrome 等真实客户端的渲染稳定时长、无 AX 结束条件和动态拼接留到 P5。R06、A06–A09。 [到底规则](../02-domains/20261210-scroll-capture.md#termination) |
| 长图文字识别 | VisionKit 短图 `contentsRect` 映射与命中成立，整张 7,600/20,000 px 图无文本。Vision 重叠分块加整图选区完成同次跨视口拖选、复制与界面保留。 [P0-04](#p0-04-evidence) | 采用短图 VisionKit、长图 Vision 分块的同一 OCR 入口，P4 验证中英混排、行内字符、系统剪贴板与资源。R04、R05、A04、A05。 [长图 OCR 规格](../02-domains/20261210-text-selection.md#long-image) |
| 原生聊天客户端 | [飞书手动与自动实测范围](#p7-dual)，Claude GUI 待测。 [P0-05](#p0-05-evidence) | 延期到 P5-07，P5 实现可用现有自造样例开发，客户端支持声明须有实际 A07/A08 结果。R06。 |

P0 的可核对记录覆盖 14:15:40 的首个预检至 17:13:48 的 Chrome 证据，历时约 2 小时 58 分。期间包含审批、1× 切换与恢复、固定签名迁移、锁屏及定向滚轮重试。记录未按人时计量，不能从这段墙钟时间推断实际投入。单项可复核数据包括 P0-02 约 180 秒等待窗口、P0-03 两路帧流等待区间、P0-04 两张样例分块识别 577/1,349 ms，以及 P0-05 两次约 1.2 秒无位移观察。各记录保留试验环境、输入和重试轨迹。 [预检时间](assets/p0-01-preflight-result.json) · [末次客户端证据](assets/p0-05-chrome-evidence-result.json)

### 2.3 P1：建立真实工程和资源生命周期

主要入口文件为 app 的 Composition/Coordination/Shell，以及 Core、Application/Documents、Imaging/Raster、MacPlatform/Capture。逐文件职责仍以[源码组织](../01-architecture/20261210-source-layout.md)为准，不一次创建全部空文件。

- [x] P1-01：建立 `App/Vistel.xcodeproj`、共享 Vistel scheme、Base.xcconfig 和本地 `Packages/VistelKit/Package.swift`；检查四个产品和 app/test 的依赖、源文件成员及 Debug/Release 并发设置，执行 SwiftPM 和应用宿主测试。见[工程实测](#p1-01-evidence)。
- [x] P1-02：实现最小强类型、错误和预算，完成 `DocumentStore` 的 create/openView/closeView/checkout 及 `ImagePipeline` 的预留、实际 RGBA8 缓冲和租约释放，验证并发取消与 owner 关闭。见[生命周期证据](#p1-02-evidence)。
- [x] P1-03：接入最小真实 `ScreenCaptureService`，验证采集前置检查与自造图像到文档及窗口的链路。开发应用实际取屏和完整三种截图交后续授权场景与 P2。见[窗口与采集证据](#p1-03-evidence)。
- [x] P1-04：实现单实例、重打开主面板、常驻状态栏、设置入口和会话窗口清理。验证进程锁、重打开和设置窗口复用、取消关闭临时窗口及保留文档。见[应用生命周期证据](#p1-04-evidence)。
- [x] P1-05：四个 package targets 均有行为测试，`WindowCleanupTests.swift` 进入共享 scheme，`check_quality.py --require-production` 实际完成 SwiftPM、Xcode 构建与宿主测试。见[生产门禁证据](#p1-05-evidence)。
- [ ] P1-06：在开发身份下反复启动/退出、菜单 tracking、取消、锁屏/换屏，验证 generation 失效、任务/流/timer/observer 终止和窗口清零；不设置自动拉起进程。已执行固定签名版启动/退出、1×/2× 显示模式切换及宿主回归。[真实锁屏/解锁](#p7-dual)外部行为通过，未实测锁屏时全部内部任务和监听的释放。见[桌面证据](#p1-06-evidence)。

完成条件：真实工程可构建启动，菜单与主面板有入口；最小图片/文档/窗口闭环可观测；门禁实际执行而非只统计源文件，A11/A13 相关基础场景通过。不得覆盖旧应用或把生产身份用于反复临时签名。

<a id="p1-01-evidence"></a>
#### 2.3.1 P1-01 工程构建与目标核验

原生 Xcode 应用 `VistelApp` 和宿主测试 `VistelAppTests` 使用显式文件成员，应用链接同仓库 SwiftPM 四个库，无远端依赖。SwiftPM 运行 8 项行为测试，覆盖像素溢出及尺寸、裁剪边界、像素预算行跨度和单屏坐标。Xcode 核对两目标的 Debug/Release 有效设置，完成 `build-for-testing` 并运行 1 项实际 AppKit 宿主测试，验证重复安装只保留一个退出菜单，移除后释放菜单。对应 R01/R08 的基础机制，A01/A11 产品场景待验收。 [构建与测试证据](assets/p1-01-engineering-result.json)

开发测试产物名为 `Vistel.app`，固定开发 bundle ID `local.snaprill.screenpin.development`，与 P0 研究探针和未来正式发行身份独立。该次验收覆盖菜单栏项与退出入口。当时的完整 P1 门禁缺少图像与文档、采集服务及窗口清理测试。

本机首次 Xcode 试构建沿用了当时机器上的自定义绝对构建目录。后续用 `SYMROOT` 和 `OBJROOT` 显式覆盖，复验 app、测试运行文件和结果均落到仓库 `local-results/DerivedData`。门禁使用同一组路径，无需修改 Xcode 全局偏好。 [Apple 对命令行构建设置的说明](https://developer.apple.com/documentation/xcode/configuring-the-build-settings-of-a-target/)

<a id="p1-02-evidence"></a>
#### 2.3.2 P1-02 图像与文档生命周期

`ImagePipeline` 以预算预留接收自造 RGBA8 像素，再生成可供 AppKit 使用的 `CGImage`。同一缓冲由多份租约独立持有，只计一次像素预算。owner 关闭后拒绝晚到导入；在 16 B 的定量样例中，仍在途的预留继续占满预算，生产者结束并释放预留后其他 owner 可再次申请。无效数据允许用原预留重试，成功转换后旧预留凭证的清理不会释放新租约。

`DocumentStore` 在创建时取得独立原图租约，最后一个有效视图关闭后取消文档登记。已完成 checkout 的独立租约仍可读像素；等待 retain 时关闭最后视图会清理晚到租约并返回取消。取消创建也释放已取得的租约，原输入 owner 保持有效。原图和文档集成测试核对像素预算最终归零。对应 R01/R08、A01/A11/A13 的基础机制，桌面采集和窗口回归留给后续增量。

SwiftPM 15 项测试、Xcode 构建与宿主回归、文档及质量检查通过。该次完整 P1 门禁尚缺采集服务和窗口清理测试。 [测试命令、输入指纹与结果](assets/p1-02-lifecycle-result.json)

<a id="p1-03-evidence"></a>
#### 2.3.3 P1-03 单帧采集与自造图像窗口

`ScreenCaptureService` 接入 `SCScreenshotManager`，以单屏空间和 epoch 核对目标，使用应用级排除过滤器、只读权限检查和单帧超时。SDK 图像经过 sRGB RGBA8 转换进入 `ImagePipeline`，由文档和窗口各自取得租约。P0 已以研究包验证实际桌面帧。P1-03 的开发应用实测权限拒绝和自造图像，开发构建的实际采集成功路径待实测。R01、R08、A01、A11、A13。 [采集接口](../../Packages/VistelKit/Sources/VistelMacPlatform/Capture/ScreenCaptureService.swift) · [P0-01](#p0-01-evidence)

AppKit 宿主测试把 2×2 自造图像转成文档并显示，逐字节对比窗口图像像素，关闭两次后窗口不可见且图像视图已解除引用。采集测试在取像前返回 `permissionDenied`。SwiftPM、Xcode 构建与宿主测试、SDK 编译和质量检查通过。完整 P1 门禁仍缺 P1-05 窗口清理测试。 [测试与检查记录](assets/p1-03-capture-result.json)

<a id="p1-04-evidence"></a>
#### 2.3.4 P1-04 应用入口、会话和窗口归属

应用以每用户临时文件上的进程锁限制同一 bundle ID 单实例，启动时显示主面板，重打开时优先显示已有文档。状态栏提供打开、截取当前屏幕、设置和退出。设置窗口显示录屏授权状态，权限请求只响应用户按钮。会话失焦或显示器变化时取消任务并清理 session 窗口，文档窗口单独持有像素与文档租约。 [应用入口](../../App/Vistel/Composition/AppDelegate.swift) · [会话协调](../../App/Vistel/Coordination/SessionCoordinator.swift)

SwiftPM 实测锁占用拒绝另一份打开，释放后可重新取得。宿主测试直接触发 AppKit 重打开和设置菜单动作，核对窗口复用。取消测试确认临时面板移除、延迟返回的图像窗口被释放且已有文档可见。真实双击、多次退出、菜单 tracking、锁屏及换屏仍按 P1-06 验证。R08、A11、A13。 [测试与检查记录](assets/p1-04-lifecycle-result.json)

<a id="p1-05-evidence"></a>
#### 2.3.5 P1-05 完整生产门禁

`python3 scripts/check_quality.py --require-production` 在本机通过。三个执行命令均返回 0，涵盖四个库的 16 项 SwiftPM 行为测试、共享 scheme 的 Xcode `build-for-testing` 和 7 项 `VistelAppTests` 宿主测试。新增窗口清理测试重复打开和关闭自造文档 12 次，每轮可见窗口均回到基线。关闭两个共享原图的文档窗口后，两个文档和窗口登记均消失，图像仓库可以重新预留全部 512 MiB 预算。该测试只预留预算，未分配 512 MiB 实际内存。R08，A11/A13 的基础回归。开发签名版的真实桌面验证仍在 P1-06。 [门禁命令与结果](assets/p1-05-production-gate-result.json)

<a id="p1-06-evidence"></a>
#### 2.3.6 P1-06 签名开发版桌面回归

该轮开发包使用 `local-results/development/Vistel.app` 和 `local.snaprill.screenpin.development`，复用 P0 已固定的本机证书，并启用 Hardened Runtime。三轮 LaunchServices 测试均复用原 PID 重开、拒绝强制启动的第二个 PID、正常退出，仅限该开发包 PID 的日志每轮均记录登记窗口为零。显示器 2 从 3840×2160 px 临时切到 1920×1080 px，再恢复原 2× 模式，签名应用在切换和恢复时均收到显示配置变化通知。该次仅使用本机单显示器。 [签名、进程与显示证据](assets/p1-06-desktop-lifecycle-result.json)

AppKit 宿主测试打开应用的原生菜单并取消 tracking，主面板仍可用。独立的会话测试验证晚到窗口与资源清理，通知注入测试验证锁屏信号路由及停止观察后旧 generation 通知被丢弃。最终生产门禁执行 17 项 SwiftPM 行为测试和 8 项宿主测试。真实锁屏和解锁仍需在签名应用运行时实测；原生状态栏点击的 Computer Use 桥接未启动，宿主菜单结果按其实际路径记录。 [测试与缺口](assets/p1-06-desktop-lifecycle-result.json)

用户于 2026-12-10 批准先继续 P2，真实锁屏与解锁留为待测并纳入 P7-01 的 A11 回归。签名开发包的已有结果按实际范围记录，P1-06 保持未勾选。

开发构建可在同一工作区复现。编译输出和中间文件明确放在仓库内，签名使用本机已固定的证书。从 `local-results/development.noindex/` 安装至 `/Applications/Vistel.app` 前退出旧测试实例并先核对新包的名称、bundle ID 和签名。 [签名与发布边界](../01-architecture/20261210-system-design.md#distribution)

```sh
derived="$PWD/local-results/development.noindex/DerivedData"
xcodebuild -project App/Vistel.xcodeproj -scheme Vistel -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$derived" \
  SYMROOT="$derived/Build/Products" OBJROOT="$derived/Build/Intermediates.noindex" \
  CODE_SIGNING_ALLOWED=NO ENABLE_DEBUG_DYLIB=NO build
```

复验时使用签名 `Vistel.app` 连续启动、重开和退出，并在已打开的开发实例上锁屏后解锁。比对 `local.snaprill.screenpin.development`、`lifecycle` 的统一日志和窗口状态。活动捕获遇到工作区切换、会话失活、显示器睡眠或锁屏信号时沿同一取消路径退出；实际录屏权限与产品采集成功仍需按当前身份验证。 [Apple 工作区会话通知](https://developer.apple.com/documentation/appkit/nsworkspace/sessiondidresignactivenotification) · [Apple 空间变更通知](https://developer.apple.com/documentation/appkit/nsworkspace/activespacedidchangenotification)

### 2.4 P2：完成冻结截图、文档与输出

- [x] P2-01：实现 DisplayCatalog/WindowCatalog、CaptureSpace/ScreenCoordinateMapper；在背景冻结前锁定目标单屏，全屏/矩形/窗口确认共用冻结帧，确认时无需重采。见[冻结采集实测](#p2-01-evidence)。
- [x] P2-02：完成反向框选、Space 调整、窗口跨屏交集、候选退出和显示 epoch 失效。尺寸/放大镜只在矩形选择中显示，取消统一清理。见[框选与窗口交互证据](#p2-02-evidence)。
- [x] P2-03：完成 DocumentValidator/CommandHistory、revision/action 去重、事务失败回滚；预览、导出和后续 OCR 共用 DocumentRenderer 的内容与坐标。见[文档事务证据](#p2-03-evidence)。
- [x] P2-04：接入唯一 ImageCodec 和 ClipboardReader/ClipboardWriter/FileImageWriter；PNG 预编码计入预算，JPEG 白底保存，拒绝非法/超大图片，不设置懒剪贴板 provider。见[图像编解码与输出适配证据](#p2-04-evidence)。
- [x] P2-05：实现 ExportService 与 revision 复核的复制并关闭；模拟剪贴板失败、磁盘满、导出期间编辑和重复动作，不丢旧图、不误关新版本。见[输出事务证据](#p2-05-evidence)。

完成条件：A01/A10 和 A13 的采集/输出路径有实测，导出尺寸及黄金图像可对比；源文档/恢复候选不含选区外桌面。用户复制成功可继续操作，复制失败不关闭，保存取消无副作用。

<a id="p2-01-evidence"></a>
#### 2.4.1 P2-01 冻结采集与窗口范围

全屏和矩形以同一显示器冻结帧为源。矩形确认按选区像素复制独立原图，释放原背景租约。窗口目录把候选绑定到显示器、epoch、WindowID、PID 和几何，窗口采集只包含该目标屏上的交集，筛选前后复核身份和范围。 [冻结确认入口](../../App/Vistel/Composition/CompositionRoot.swift) · [Apple 窗口内容过滤器](https://developer.apple.com/documentation/screencapturekit/sccontentfilter/init%28display%3Aincluding%3A%29)

宿主测试分别确认完整 2×2 帧、从背景裁出的单个绿色像素和窗口的冻结单像素。三个确认均只使用各自已有的帧。几何测试覆盖负坐标及双倍像素网格的跨屏交集。已授权的签名研究构建链接生产采集模块，按 PID 与窗口标识捕获自造滚动窗口，得到 1160×884 px，并核对窗口内容的亮暗像素。该次未保存图像，开发应用的实际三种交互仍在后续阶段验收。R01，A01/A13。 [门禁、研究实测与局限](assets/p2-01-frozen-capture-result.json)

<a id="p2-02-evidence"></a>
#### 2.4.2 P2-02 框选、窗口预览与会话清理

主面板可指定显示器，菜单栏按鼠标位置选择显示器。矩形蒙层绘制冻结背景，支持反向拖拽、边界限制及按住 Space 移动现有选区。尺寸和放大镜使用同一冻结帧。窗口预览按指针选择最前有效候选，跨屏时提示只截目标屏交集。确认检查候选仍存在且身份/几何匹配，继续使用已展示窗口帧。显示配置变化或退出会话清理蒙层与未交接的图像租约。 [交互控制](../../App/Vistel/Features/Capture/CaptureController.swift)

宿主测试使用自造帧和仅交给本应用视图的 AppKit 事件，核对反向拖拽后只输出指定绿色像素、Space 移动不改变选区大小、跨屏起点拒绝、窗口候选退出和显示 epoch 失效。首次宿主运行通过窗口分发键盘事件时有一项超时，复测在已定位的视图上直接投递事件。最终生产门禁通过 18 项 SwiftPM 测试和 14 项宿主测试。真实物理跨屏与签名开发应用的三种录屏路径留在 P2 场景验收。R01、R08，A01/A11/A13。 [测试证据](assets/p2-02-selection-result.json)

<a id="p2-03-evidence"></a>
#### 2.4.3 P2-03 文档事务与共享渲染

文档 actor 先验证整笔裁剪事务，再提交新 revision。相同 ActionID 与参数返回原收据，收据重放保持当前内容。过时 revision、冲突 ActionID 或无效裁剪保留原 crop 与历史。撤销和重做生成递增的 revision，撤销后的新编辑清除重做记录。 [文档仓库](../../Packages/VistelKit/Sources/VistelApplication/Documents/DocumentStore.swift)

开发应用预览、全分辨率导出和 OCR 渲染入口从同一 checkout 得到原图和 crop。自造 2×2 图中，三种用途都取得从 `x=1` 开始的同一列绿色像素。预览再缩为 1×1 时仍只有绿色。生产门禁通过 22 项 SwiftPM 和 14 项宿主测试，保留 3 项既有研究警告。实际编码、复制与保存留在后续 P2 增量，文字识别留在 P4。R02、R03，A02/A10。 [门禁与像素证据](assets/p2-03-document-result.json)

<a id="p2-04-evidence"></a>
#### 2.4.4 P2-04 图像编解码与输出适配

ImageIO 在像素解码前验证格式、页数与尺寸。编码通过受预算控制的缓冲区，成品按编码字节数持有，PNG 保留 alpha，JPEG 使用白底。菜单栏的「打开剪贴板图像」将支持的编码数据交给同一解码器。剪贴板写入准备好的 PNG 数据，文件写入原子替换且排除应用数据目录。 [ImageIO 编码背景色](https://developer.apple.com/documentation/imageio/kcgimagedestinationbackgroundcolor) · [Core Graphics 编码数据消费者](https://developer.apple.com/documentation/coregraphics/cgdataconsumer/init%28info%3Acbks%3A%29)

生产门禁通过 25 项 SwiftPM 和 16 项宿主测试。测试核对 2×2 PNG 透明像素、JPEG 白色像素、60,001 px 宽的有效 PNG 在尺寸检查时被拒绝，以及容量不足时归还编码预算。独立命名剪贴板中的 PNG 在原租约释放后仍能导入并逐字节匹配窗口预览；临时目录验证覆盖已有导出和经符号链接访问应用数据目录的拒绝。保存面板与版本复核在 P2-05 接入。R07，A10/A13。 [测试证据](assets/p2-04-codec-result.json)

<a id="p2-05-evidence"></a>
#### 2.4.5 P2-05 输出事务、保存与版本复核

编辑窗口的右键菜单接通真实复制和保存入口。导出固定文档 revision 与源图租约，重复动作共用输出结果。图片写入剪贴板成功后，文档 actor 同步核对 revision 并移除匹配的视图 token。若导出期间产生新 revision，编辑窗口保留并提示已复制较早版本。 [导出服务](../../Packages/VistelKit/Sources/VistelApplication/Export/ExportService.swift) · [保存面板](https://developer.apple.com/documentation/appkit/nssavepanel)

最终门禁通过 25 项 SwiftPM 和 22 项 AppKit 宿主测试。六个输出用例覆盖右键复制并关闭、保留其他窗口、命名剪贴板与磁盘满故障注入、并发编辑和重复动作、1×2 PNG 逐字节黄金图对照，以及取消原生保存面板。磁盘容量通过文件 port 注入失败。A10 的长截图路径由 P5-08 验证。R07，A10/A13。 [门禁与故障证据](assets/p2-05-export-result.json)

<a id="p2-exit-evidence"></a>
#### 2.4.6 P2 阶段出口的真机证据

同一名称 `Snaprill.app`、bundle ID 和既有 designated requirement 的开发包通过严格签名检查。真机连续三轮启动，重开均复用原实例，额外实例均退出，主实例均正常清理退出。同签名 XCTest 宿主放入无效显示器用例，录屏预检返回 `permissionDenied`，未取帧。桌面控制桥通过包路径和 bundle ID 尝试均未启动，签名开发应用实际三种截图交互仍待验证。 [签名与宿主证据](assets/p2-05-export-result.json)

本次只读核对有一台在线且活动的外接显示器，1920×1080 point、3840×2160 backing px。A01 要求同时连接两台独立显示器并验证左侧或上方排列、不同 DPI 和跨屏窗口仅导出目标屏交集。P0 单屏 1×/2× 实验、P2-01 探针和 P2-02 的合成跨屏几何仍是各自范围的证据。用户同意双屏场景待测，纳入 P7-01 的 A01 实机回归，继续 P3。

2026-12-21 复核时，原开发包严格签名校验通过，签名身份在钥匙串显示过期（CSSMERR_TP_CERT_EXPIRED）。新构建无法使用该身份签名，原开发包保留。系统级录屏授权记录中未查到该开发版的 bundle ID、应用路径或可执行文件路径，用户级记录不可读。桌面控制桥启动失败，独立应用内的录屏预检仍待确认。此前的同签名测试宿主结果继续按宿主范围记录。按固定开发包路径筛选的系统日志中也没有匹配的录屏判定。同一标识下本轮有记录的是 DerivedData 目录中的测试宿主。未触发新的权限请求或重置。原包内 Apple Development 证书和项目固定身份相符，于 2026-12-16 06:09:33 UTC 过期，用户和系统钥匙串可用签名身份均为零。新证书就绪后须复核团队、指定要求及原包身份，不自动替换。

同日用户新建证书后再次核验。登录和系统钥匙串内，原团队的两张 Apple Development 证书均已过期，唯一有效的开发签名身份属于另一团队。用 `codesign -dv --verbose=4` 对比原包 TeamIdentifier 和公开证书 OU，并以 `codesign -d -r-` 确认原包指定要求绑定证书 CN，新证书的 OU、CN 均与原包不一致。原包仍通过严格签名校验。未将证书或账号信息写入仓库。

基于 `8d36b6b` 的 Debug 临时包构建通过。显示名称、包名、可执行文件名和 bundle ID 与原开发包相符，含 `--check-screen-recording` 入口。此次核对未替换原包或更改本地固定身份，待用户确认签名团队后再签名和启动预检。预检只查询权限，不能替代 A01 的实际采集回归。

用户确认改用新团队并完成钥匙串授权后，签名临时包、严格校验、核对团队与证书、备份原包并更新开发路径及本机固定身份。之后沿用 `local-results/p0-01/signing-identity` 指定的证书，签名前检查其可用性，签名后核对开发包的指定要求、显示名称和 bundle ID。身份变化需重新确认，私钥和本地身份文件不入库。

新开发包为屏笺 0.1.0（1），路径仍为 `local-results/development/Snaprill.app`，bundle ID 为 `local.snaprill.screenpin.development`，已启用 Hardened Runtime。三轮启动和退出均通过，重开复用同一进程，重复启动的实例退出。通过 LaunchServices 在固定路径启动独立开发包，传入 `--check-screen-recording`，应用自身的预检返回 false。此次没有请求或重置录屏权限，也未取帧。实际采集待新签名获准后复测。 [签名与复验证据](assets/p4-05-foreground-result.json)

### 2.5 P3：完成基础工具栏和贴图

- [x] P3-01：建立共享 CanvasView/CanvasTransform/CanvasEventRouter、命令路由和工具栏，模式互斥，图片/文字复制语义明确。见[共享画布验证](#p3-01-evidence)。
- [x] P3-02：实现选择、矩形、椭圆、直线、箭头的绘制/命中/移动/调整；颜色、线宽、Shift 约束与一次手势一次 Undo 一致。见[图形标注验证](#p3-02-evidence)。
- [x] P3-03：实现画笔、中文多行文字/输入法、马赛克参数；同一 renderer 负责预览和输出，马赛克只处理底图的规则清晰。见[画笔、文字和马赛克验证](#p3-03-evidence)。
- [x] P3-04：实现非破坏裁剪、10%—800% 缩放、适应窗口、100%、指针缩放和跨 DPI 重映射；crop/viewport 与历史分开。见[裁剪与视口验证](#p3-04-evidence)。
- [x] P3-05：实现编辑器转贴图 token 交接、多张独立贴图、置顶/拖动/裁剪/缩放及右键复制并关闭；失败不销毁原视图。见[贴图交接与独立窗口验证](#p3-05-evidence)。
- [x] P3-06：逐项核对 R02 工具入口及 R10 图标/选中/禁用/悬停/VoiceOver 名称；窄窗口保留关闭入口，不出现第二套工具状态。见[工具栏入口与辅助功能验证](#p3-06-evidence)。
- [ ] P3-07：执行 A02/A03/A10 与 100 次清理回归，覆盖图形组合、Undo/Redo、裁剪后复制及最后视图释放。见[组合标注、长图复制和清理回归](#p3-07-evidence)。

完成条件：R02 所有入口齐全；OCR/长截图入口在对应阶段完成前不能宣称可用。R03/R10 的基础编辑与贴图行为通过，截图和贴图共享同一工具命令，不能仅完成截图编辑器。

<a id="p3-01-evidence"></a>
#### 2.5.1 P3-01 共享画布与窗口命令

编辑器用 NSScrollView 显示画布。源像素、裁剪起点、视图 point 和 backing scale 通过同一个 CanvasTransform 变换。选择与平移互斥，Esc 回到选择。窄窗把放不下的动作放入「更多操作」，关闭按钮仍可用。文字输入持有焦点时，Cmd-C 交给文字选区，空选区保持剪贴板；工具栏「复制图片」明确输出 PNG。OCR 分析和分块选字留在 P4。

macOS 27.3、Xcode 27.3、Swift 6.4.4 环境中，SDK 编译探针和生产门禁通过。命令显式指定所选 Xcode 的 macOS SDK，解决源码审计工具直接调用 swiftc 时未定位标准库的问题。25 项宿主用例通过，覆盖带偏移的裁剪坐标往返、选择与平移切换、窄窗关闭及文字和图片复制。Xcode 另报 CoreDevice 与 iOS 模拟器版本不匹配，macOS 构建和测试正常结束。R02/R10，A02/A10。 [门禁与宿主证据](assets/p3-01-canvas-result.json)

<a id="p3-02-evidence"></a>
#### 2.5.2 P3-02 图形标注与历史

矩形、椭圆、直线和箭头共用源像素路径。选择工具命中描边和箭头，拖动控制点改变形状。Shift 约束正方形、正圆或 45° 倍数的直线。拖动预览与已提交的对象分开，松开鼠标提交一个事务。颜色和线宽以原图为准。画布底图与可编辑对象分开，复制、导出和 OCR 输入共用同一个形状渲染器。

在 macOS 宿主内用 100×100 自造透明图输入连续拖动事件，验证只增加一个版本、移动、改色、改线宽、删除和撤销重做。取消后迟到的鼠标抬起没有写入。重复 ID 事务整体回滚。带偏移的 70×70 裁剪在预览、导出和 OCR 输入的同一上方像素为红色，镜像位置保持透明。生产门禁与 29 项宿主测试通过，警告仅为既有研究探针的三项长度提示。R02、A02/A10。 [门禁与宿主证据](assets/p3-02-shapes-result.json)

<a id="p3-03-evidence"></a>
#### 2.5.3 P3-03 画笔、文字和马赛克

在 64×64 黑绿竖纹自造底图上先画红点，再添加块宽 12 px 的马赛克。底图处理区域相邻绿色通道均为 127，外部竖纹不变，红点保留。预览、导出和 OCR 的 RGBA8 相同，撤销恢复竖纹。连续采样超过一万点后保留同一笔画和首尾点。非法参数事务整体回滚。

首次运行 NSTextView 未保留组合文本。为编辑框明确建立文本存储、布局与容器后复验，组合阶段不能提前提交或取消整个编辑框，多行中文确认只增加一个版本，输出两行可见，撤销一次移除。另一次组合取消测试中，宿主在 XCTest 错误观察器中异常退出。改用输入上下文取消组字后，4 项定向测试、生产门禁和 33 项宿主测试通过。测试通过应用自己的 AppKit 视图投递事件并调用 setMarkedText 和 insertText，系统中文输入法的真实候选窗与 Esc 操作仍在 A02 验收范围。R02、A02/A10。 [门禁与复验记录](assets/p3-03-content-result.json)

<a id="p3-04-evidence"></a>
#### 2.5.4 P3-04 裁剪与视口验证

1000×800 自造图像在编辑窗口完成裁剪、取消、重新裁剪、复制、撤销及重做。剪贴板 PNG 与确认框同尺寸，撤销回到原图，缩放不产生文档历史。定向测试另覆盖边角控制点、裁剪框移动、10% 和 800% 上下限、指针锚点不超过 1 point 的偏差及 1×/2× 变换往返。生产门禁与 36 项宿主测试通过。物理跨屏移窗仍待测。R02/R03、A02/A03/A10。 [验证证据](assets/p3-04-viewport-result.json)

<a id="p3-05-evidence"></a>
#### 2.5.5 P3-05 贴图交接与独立窗口验证

贴图先取得同一文档的新视图 token，装配并显示成功后再关闭原编辑器。剪贴板图像也可以直接打开为贴图。宿主验证沿用同一原图、裁剪和缩放，撤销恢复原图，关闭最后一个视图后读取返回 notFound。注入新视图预览资源不足时，原窗口仍可切换工具，关闭后无残留文档。两张贴图分别切换置顶和拖动，右键复制并关闭只影响当前图。生产门禁与 39 项宿主测试通过。R02/R03/R07、A03/A10。 [验证证据](assets/p3-05-pins-result.json)

<a id="p3-06-evidence"></a>
#### 2.5.6 P3-06 工具栏入口与辅助功能验证

在编辑器和贴图逐项核对 23 个按钮的符号、至少 28 point 的点击区域、辅助功能名称及悬停帮助。21 个已接入的动作具有键盘入口。文字识别与长截图在各自阶段之前禁用并显示原因。撤销和重做取决于文档历史。宽 160 point 的窗口保留关闭按钮，按 A 选箭头、从更多菜单切换画笔，共用一个选中状态。编辑器测试按职责移入 Editor 目录。生产门禁和 41 项宿主测试通过。R02/R10、A02。 [验证证据](assets/p3-06-toolbar-result.json)

<a id="p3-07-evidence"></a>
#### 2.5.7 P3-07 组合标注、长图复制和清理回归

生产门禁与 44 项 macOS 宿主测试通过。自造 128×160 透明图叠加矩形、椭圆、直线、箭头、画笔、中文和马赛克，撤销重做并交接贴图后，预览与复制的 PNG 解码结果逐字节相同。保留[组合标注对照图](assets/p3-07-combination.png)。128×7600 长图贴图通过右键执行复制并关闭。模拟写入失败时原窗口保留，导出期间裁剪时只复制旧版本且保留窗口，重试后输出 100×7000 并关闭，另一窗口保持可见。

最初 100 轮宿主 RSS 从约 119 MiB 增至 161 MiB，增加弱引用观测后另一次测到 71 个窗口对象。关闭临时窗口动画并禁用窗口自动恢复与合并标签页后，RSS 仍有波动，少量已清空的隐藏窗口未及时释放。对宿主残留窗口执行无内容的引用追踪，发现通向 XCTest 等待器外层自动释放池的直接强引用。改为每轮单独排空自动释放池，在池外检查登记数量，最终检查弱引用。原始异常和复测数据均保留。

每轮验证最后视图已从文档库移除，登记窗口、图像租约和计费字节归零。100 轮后再空闲 1 秒，窗口、贴图、工具栏、控制器与画布弱引用计数均为零。最终整组测试第 1 和第 100 轮的宿主常驻内存分别为 190.3 和 186.6 MiB，附原始字节采样。此处只覆盖测试宿主和自造底图，不能推断所有 SDK 缓存来源或实际录屏路径表现。

A10 宿主路径通过。A02 的中文输入法真实候选窗和悬停提示、A03 的实体双屏跨 DPI 移窗、A11 的真实截图与桌面中断回归仍待测。按用户要求保留双屏和真实锁屏待测状态。P3-07 保持未勾选，用户同意将剩余桌面回归列入 P7-01 待测并继续 P4。R02/R03/R07/R08/R10。 [验证证据](assets/p3-07-regression-result.json)

### 2.6 P4：完成跨行、跨视口 OCR

- [x] P4-01：实现 ImageAnalysisQueue、OCRCoordinator 与分析适配；统一串行调度 VisionKit 和 Vision 分块，超时或取消时丢弃晚到结果。见[识别队列与超时复验](#p4-01-evidence)。
- [x] P4-02：分析当前 crop 和已提交标注扁平图，绑定 DocumentID/revision/generation；短图 overlay 与长图合并后的行和字符共用 CanvasTransform，验证分块边界去重及预算。见[裁剪与识别坐标验证](#p4-02-evidence)。
- [x] P4-03：实现多行/跨三个 viewport 连续选择、边缘自动滚动、Cmd-A/Cmd-C/菜单 Copy 的统一路由；空选区不复制全文，写失败保留界面。见[跨视口选字与复制](#p4-03-evidence)。
- [x] P4-04：只保留一个 OCR 图标，隐藏系统附加入口/放大镜；文字命中为 I-beam，退出恢复光标，复制后保留选区且可回标注/裁剪。见[单入口与编辑恢复](#p4-04-evidence)。
- [ ] P4-05：执行 A04/A05，覆盖中英混排、无文字、细字缩小提示、缩放换屏、OCR 中编辑/Undo/关闭、多个窗口竞争。见[混排长图与识别中断回归](#p4-05-evidence)、[前台复验](#p4-foreground)和[通用剪贴板复验](#p4-general)。

完成条件：R04/R05 在规定样例上有真实剪贴板及交互证据；单纯识别全文或只选可见一屏不能通过。若系统路线不满足跨视口选字，先修订实现方案，保留该工作包未完成。

<a id="p4-01-evidence"></a>
#### 2.6.1 P4-01 识别队列与超时复验

VisionKit 短图和 Vision 分块共用一个队列。10 秒超时只解除界面等待，SDK 请求实际结束前返回 busy。取消时停止后续分块，独立图像租约保护仍在运行的请求。定向测试用可控制的挂起任务覆盖超时、取消、晚到结果及队列恢复。真实空图初测报连接中断，未确定原因。白底和透明空图分别复验均进入 noText，重复代次被拒绝。生产门禁、48 项宿主测试、53 项检查器自检和 SDK 编译探针通过。R04、A04/A05。 [验证证据](assets/p4-01-queue-result.json)

<a id="p4-02-evidence"></a>
#### 2.6.2 P4-02 裁剪与识别坐标验证

R04 / A04、A05 的映射子集通过。当前裁剪和已提交矩形扁平化后绑定文档、版本和代次，短图检查 610×330 像素、标注颜色、原生 overlay 归一化宽度、缩放保持版本和 Undo 清理。5,200 px 样图的 1,024 / 2,048 边界各一行，共四行，字符插入点有序，分析结束计费回到基线。20,000 px 几何测试覆盖 0.1×、1×、8× 缩放和可见分块上限，实图交互留 P4-05。生产门禁、51 项宿主测试和 SDK 编译探针通过。 [验证证据](assets/p4-02-mapping-result.json)

<a id="p4-03-evidence"></a>
#### 2.6.3 P4-03 跨视口选字与复制

R04、R05 / A04、A05 的宿主交互子集通过。AppKit 自造 7,600 px 图从首行第 3 个字符开始，同次拖到下边缘，计时器滚过至少 3 个视口，松手停止，选区跨多行且排除末行。窗口 Cmd-C 和菜单复制核对命名剪贴板，空选区保持 changeCount，退出后拒绝旧代次。VisionKit 短图 Cmd-A/C、清空和写失败保留窗口与选区通过。生产门禁、53 项宿主测试和 SDK 编译探针通过。系统通用剪贴板、实际桌面与混排留 P4-05。 [验证证据](assets/p4-03-selection-result.json)

<a id="p4-04-evidence"></a>
#### 2.6.4 P4-04 单入口与编辑恢复

R04、R05 / A04 的 AppKit 宿主回归通过。编辑与贴图共用一个 OCR 工具，窄窗折入更多，选字时隐藏编辑选项和 VisionKit 附加入口。首轮发现原生命中上下镜像，按左上原点转换后，适应窗口和原始大小均命中首词且镜像空白返回箭头。复制后 Esc 清选区、再 Esc 退回编辑，实际用画布事件画箭头，贴图缩放保留选区并可切回裁剪。55 项宿主测试、生产门禁、53 项检查器自检和 SDK 编译探针通过。桌面光标外观及放大镜仍需目视确认。 [验证证据](assets/p4-04-mode-result.json)

<a id="p4-05-evidence"></a>
#### 2.6.5 P4-05 混排长图与识别中断回归

R04、R05 / A04、A05 部分通过。生产门禁三个命令成功，60 项 macOS 宿主用例中 59 项通过，1 项缺少前台条件跳过。自造 7,600 / 20,000 px 图片分别通过同次拖选滚动至少三个视口，Cmd-C 结果与选区逐字相同。20,000 px 图含中英混排，0.1×、1×、2× 定位末行并保留选区，反向重选末行通过。另验 14 px 细字提示、空图回编辑、准备快照时裁剪和撤销及关闭、Vision 运行中第二窗口忙碌和首窗关闭后重试。窗口全部关闭后计费字节归零。词内插入点可能由等分得到，复杂分栏和细字准确率未作保证。

短图原生窗口拖选初试命中系统文字视图，但宿主没有获得前台焦点，选区为空。请求激活并重试仍未取得焦点。保留用例，缺少前台焦点时明确报告跳过，待在前台重跑。系统通用剪贴板当时非空，仅用命名剪贴板验证，通用剪贴板和光标、放大镜的桌面目视检查待测。仅检测到一块屏幕，跨屏按用户要求待测。原签名开发包保持不变，未据此推断录屏权限。P4-05 与工作包均未结项。 [验证证据](assets/p4-05-regression-result.json)

<a id="p4-foreground"></a>
#### 2.6.6 P4-05 前台短图选字复验

A04 / R04、R05 的前台宿主复验通过。仅请求激活时，菜单栏测试宿主仍在后台。切换测试进程的激活策略并重开同一进程后，首次尝试宿主已激活、编辑器仍未成为键窗口。现在等激活完成再前置编辑窗口，核实进程和窗口焦点后才投递进程内鼠标事件，结束后恢复激活策略。此变更只涉及 XCTest，签名开发包未改动。抽取事件辅助函数时一次测试构建失败，改为只依赖 NSView 后重新跑完整门禁。

在 680×480 自造四行样图上，从第一行拖到第三行中间，选区包含前三行的文字并排除第四行。Cmd-C 写入独立命名剪贴板，结果与选区相同，窗口和选择保留。空白处和文字处分别实测 AppKit 当前光标为箭头和 I 形。编辑器视图附件显示一个 OCR 入口和连续选区，没有截图放大镜。该附件只渲染自造样图窗口内容，不含系统桌面。生产门禁通过，60 项宿主测试全部通过，无跳过，无新增警告。系统通用剪贴板非空，未读取或覆盖内容。实体双屏继续待测。P4-05 保持未勾选。 [自造图选区](assets/p4-05-foreground.png) · [复验证据](assets/p4-05-foreground-result.json)

<a id="p4-general"></a>
#### 2.6.7 P4-05 系统通用剪贴板复验

2026-12-22，单屏 A04、A05 的 Cmd-C 复验通过。显式启用独立测试宿主的 `SCREENPIN_EMPTY_CLIPBOARD_TRIAL=1`，用真实的 NSPasteboard.general 复制短图原生三行选区、7,600 px 长图和 20,000 px 混排长图的跨视口选区，最终分别为 52、382、385 个字符。逐项比对文字与选择模型，窗口和选区均保留。写入前检查剪贴板为空且 changeCount 未变，仅在仍持有本次写入时清理，测试后为空。常规门禁不启用该选项，60 项宿主测试全部通过。 [复验记录](assets/p4-05-general-result.json)

开发包签名和名称未改动。独立应用的录屏预检仍返回 false，未取帧。实体双屏未接入，P4-05 保留未勾选，按既定双屏延期范围在 P7-01 补测。继续 P5 独立的长截图逻辑验证。

### 2.7 P5：完成滚动截图和事务拼接

- [x] P5-01：实现 ScrollSession/ScrollScheduler/Clock/StitchPort；准备、等待目标、运行、暂停、完成、取消和 partial 失败均可终结，UI 不越层持有 engine。 [会话证据](#p5-01-evidence)
- [ ] P5-02：实现 ScrollTargetResolver、AX/定向事件驱动与 registry token；每步验证 pid/window/前台/空间，投递前取消检查后不再 await；驱动失败安全转手动。 [驱动证据](#p5-02-evidence) · [定向投递复验](#p7-chrome-delivery) · [窗口内坐标修复](#p7-chrome-strict)
- [x] P5-03：实现 ScreenStreamSource 的 epoch operation owner、最新帧缓冲及 retain 交接；暂停 stop/join/releaseAll，丢弃/取消 buffer 无残留，恢复使用新 epoch。 [帧流证据](#p5-03-evidence)
- [x] P5-04：实现梯度对齐、局部运动 mask、固定头尾、候选 propose/commit/discard/finalize；重复/拒绝帧不改变已提交图，内存/像素预算在分配前校验。 [事务拼接证据](#p5-04-evidence)
- [x] P5-05：实现 idle 后延迟验证、收敛/实际位移校准、confirmed/probable bottom 区分及 120 s 活跃时间限制；暂停时间不计，不把初始不动判到底。 [调度证据](#p5-05-evidence)
- [x] P5-06：实现非激活控制条、暂停/恢复/完成/放弃、临时热键、首帧及已提交 revision 预览；无放大镜，不把捕获原始帧伪装成已拼结果。 [控制条证据](#p5-06-evidence) · [系统热键与手动滚动](#p7-chrome-input) · [实体滚轮穿透](#p7-physical-wheel)
- [ ] P5-07：执行 A06—A09：Chrome 动画/固定头尾，飞书历史加载/重复消息，Claude GUI、无重叠/反向/整幅动画及目标关窗；登记三个客户端的实际 bundle ID/版本、自动/手动和稳定等待。补齐 [P0-05 延期项目](#p0-05-evidence)。已记录[飞书手动与自动对照](#p7-dual)。 [客户端预检](#p5-07-evidence)
- [x] P5-08：长图转普通文档后执行 A10，右键复制并关闭成功；取消/资源上限/对齐暂停均保留最后已提交结果或明确放弃。 [长图输出证据](#p5-08-evidence) · [原生右键复验](#p7-native-menu)

完成条件：R06/R07 与 A06—A10 对应路径通过，最终图对照自造锚点无断行、重复或缺段；初始预览不空白，暂停无后续输入。兼容表区分自动、手动、回退和失败，回退不算该客户端自动通过；主目标的兼容缺口保留在交付状态，不能直接写“全面兼容”。

<a id="p5-01-evidence"></a>
#### 2.7.1 P5-01 会话状态与租约

9 项自造帧测试通过。确认前不采集，暂停撤销迟到候选，恢复拒收旧批次，订阅取消会暂停。权限撤回时保留最后已提交版本，损坏帧或文档生成失败后仍能预览和放弃。完成与取消并发只产生一个终态，重复完成不增加视图。生产门禁通过 34 项 SwiftPM、60 项宿主测试。3 条既有探针警告未放宽规则。R06，A06–A09/A13 的会话层。 [测试证据](assets/p5-01-session-result.json)

本次用注入的输入和拼接实现验证会话，不采集桌面，不代表真实客户端或拼接算法已通过。实现与证据同一提交，可用 git log --diff-filter=A 追溯该证据文件。

<a id="p5-02-evidence"></a>
#### 2.7.2 P5-02 目标绑定与输入安全

实现目标解析、AX 与定向事件投递、会话绑定及释放。8 项测试覆盖重解析、错误代次、进程/窗口/焦点/空间变化、最后一次取消检查、失权与动作失败转手动。使用真实 CGEvent 构造向下滚轮并读取参数，未投递。SDK 类型检查、42 项 SwiftPM 和 60 项宿主测试通过。R06，A06–A09/A13。 [测试证据](assets/p5-02-target-result.json)

临时 Swift 进程只读预检显示辅助功能与定向投递权限均为 false，不能据此判断开发包权限。开发包可分别使用 --check-screen-recording 与 --check-scroll-access 查询，无授权请求或事件投递。真实系统输入与客户端回退尚无本增量实测，任务保留未勾选，按顺序继续同阶段不依赖投递的帧流验证。实现与证据同一提交。

P5-02 候选包使用同一固定证书重新签名，显示名、可执行文件名、Bundle ID 和指定签名要求均与上一开发包一致。已备份旧开发包。独立进程实际查询的录屏、辅助功能和定向事件投递均未放行，未尝试实际输入。 [签名包预检](assets/p5-02-signed-access.json)

<a id="p5-03-evidence"></a>
#### 2.7.3 P5-03 像素流与批次回收

8 项定向测试通过。用真实 CVPixelBuffer 检查回调结束后的像素通道和寿命，用注入的驱动与实际 ImagePipeline 检验旧批次拒收、单次领取、idle 覆盖、停止清空未确认帧、消费者取消、采集对象释放、启动失败、中断及迟到单帧。停止后只保留已交给会话的租约，明确释放后计费为零。生产门禁通过 50 项 SwiftPM 和 60 项宿主测试，SDK 探针仅做类型检查。R06，A06–A09/A13。 [测试证据](assets/p5-03-stream-result.json)

初验使用的 P5-02 签名包不含帧流实现，当时未启动真实 SCStream。2026-12-22 用户授权后，固定签名的测试宿主对 Chrome 自造页完成 SCStream 启动、首帧显示、暂停 5 秒、恢复、完成和窗口清理。真实帧流与前述租约测试一并满足 P5-03。未把宿主操作当作独立开发包的物理键鼠结果。 [实机复验](#p5-07-live)

<a id="p5-04-evidence"></a>
#### 2.7.4 P5-04 梯度对齐与事务拼接

10 项定向测试通过。96×120 自造图包含 10 px 固定头、8 px 固定尾，分别位移至 24、60、95、120 px，四次提交后的结果逐字节匹配预期图。稀疏内容可拼，局部变化不增长，重复列表、反向、跳跃、整幅动画和已确认固定区域消失均能拒绝并保留原图。过期候选与重复提交不会重复增长。内存不足与 60,000 px 边长上限均保留已有结果。预览最长边 2048 px，最终图保留原尺寸。

生产门禁通过 60 项 SwiftPM 和 60 项宿主测试。3 条既有探针警告不涉及本次改动。R06，A06–A09/A13 的拼接逻辑。真实客户端画面质量与稳定等待由 P5-07 验证。实现与证据同一提交。 [测试输入与结果](assets/p5-04-stitch-result.json)

<a id="p5-05-evidence"></a>
#### 2.7.5 P5-05 观察、收敛与停止

新增 12 项自动用例。验证 200 ms 稳定等待、800 ms 静默回查、1.2 s 观察上限、实际位移校准、可信与推测到底条件、两次无位移转手动、丢失焦点暂停、等待与暂停计时、120 s 时限前停止新输入，以及实际拼接引擎只测量不提交。注入式驱动走完整会话单步路径。29 项滚动相关测试、全量 72 项 SwiftPM 和 60 项宿主测试通过。保留 3 条既有探针警告。R06，A06–A09/A13。 [测试证据](assets/p5-05-scheduling-result.json)

本项核验调度逻辑。开发包的系统权限预检未通过，未实际取帧或发送输入，实际目标响应时间、滚动条可信度与兼容性仍待 P5-02/03 和 P5-07 实测。实现与证据同一提交。

<a id="p5-06-evidence"></a>
#### 2.7.6 P5-06 控制条与预览

6 项 AppKit 宿主测试通过。首轮发现两条边框与选区相交，改为向外对齐并避让 1 point 后保持原断言复测。覆盖非激活、边框穿透属性、快捷键不可用时的按钮暂停、已有文档入口、手动首帧、暂停恢复、完成转文档、焦点切换、放弃及面板清理。使用自造图、注入式前台进程和输入端口，不发送全局键鼠事件。生产门禁通过 72 项 SwiftPM 和 66 项宿主测试，SDK 类型探针通过。3 条既有探针警告与本次改动无关。R06，A06/A09/A13。 [测试证据](assets/p5-06-controls-result.json)

普通测试宿主与固定签名独立包分开验收。首轮尚缺真实跨进程焦点、滚轮穿透、暂停快捷键投递及实时预览。后续由[兼容模式与预览](#p7-chrome-compatibility)、[系统暂停热键](#p7-chrome-input)和[实体滚轮](#p7-physical-wheel)补齐。实现见 `c0adbe6`、`826f972`、`13fbe4e`，补测对应工作树指纹另存。

2026-12-22，含长截图控制条的开发包（源码 `c0adbe6`）通过严格验签。证书与本地固定身份一致，指定签名要求、显示名、可执行文件名和 Bundle ID 均未改变。已备份上一开发包。14:10 和 14:24 分别由新版独立进程预检，录屏、辅助功能和定向事件投递均返回未允许。两次预检均未请求权限、采集屏幕或发送输入。R06，A06/A13。 [签名与权限复查记录](assets/p5-06-signed-access.json)

14:42 用户授权后由同一签名开发包再次独立预检，录屏、AX 进程信任和定向事件投递均返回允许。二进制 SHA256 与授权前一致。预检不读取目标 App 授权列表，Chrome 实际滚动和取帧需单独验证。

<a id="p5-07-evidence"></a>
#### 2.7.7 P5-07 客户端预检

原机器只读查询命中 Chrome 主应用 com.google.Chrome 159.0.8154.108，另有不同标识的启动代理，未作为目标。P0 的 158 版证据不作为本次通过依据。应用目录和 LaunchServices 指定标识查询没有找到飞书及 Claude 图形客户端。未启动客户端、未调用外部模型。A06–A09 的真实客户端回归未通过验收，开发包权限已放行，客户端实际行为仍需单独核验。 [查询范围与版本](assets/p5-07-client-preflight.json)

Chrome 自造长页使用独立配置、随机标题标识、固定头尾、渐变和本地画布视频。常规门禁只验证标题标识、视口和滚动计数解析，未启动 Chrome。72 项 SwiftPM 和 70 项宿主测试通过，SDK 类型探针通过，保留三条既有研究代码警告。新增用例首轮长度警告和空集合检查错误已修正。 [常规门禁证据](assets/p5-07-chrome-harness.json)

实机复验需使用同一固定证书的独立测试宿主，在已解锁的单屏桌面上对 `VistelAppTests/ChromeScrollTests` 单独运行。在测试用的 xctestrun 副本中设置 `VISTEL_CHROME_TRIAL=1` 和 `VISTEL_CHROME_PATH` 指向本机正式 Chrome 应用包。核对测试宿主权限、隔离进程与窗口标识、暂停 5 秒前后的滚轮计数、位移、最终图高及结束原因。手动模式的按钮动作不覆盖物理滚轮、系统快捷键和真实右键，逐行核对使用解码后的分隔线像素。仅执行常规分支不能作为 A06 验收依据。

<a id="p5-07-live"></a>
**2026-12-22 Chrome 159.0.8154.108 复验**。单外屏，1920×1080 px，1×。同证书签名的测试宿主共执行 6 组隔离样例。独立开发包已在原路径备份更新，严格验签通过，叶证书、指定要求、应用名称和 Bundle ID 保持一致，更新后三项权限预检仍为允许。正式安装未改动。 [命令、样例指纹与逐轮记录](assets/p5-07-chrome-live.json)

| 范围 | 实测结果 |
| --- | --- |
| A06 控制与回退 | 非激活面板由 AppKit 动作驱动，显示首帧、暂停 5 秒、恢复并完成，登记窗口归零。前台页面偏移与滚轮计数在暂停时未变。系统报告整屏顶层窗口遮挡选区，自动绑定返回空，回退手动，向客户端发送的滚动为零。未绕过遮挡检查或终止覆盖进程。 |
| A06 页面位移与拼接 | 由本地测试页响应样例信号自行移动，真实录屏取帧，拼接器不接收页面偏移。选区 464×609 px，在渐变、局部视频和固定头尾下移动 10 步共 1,647 px，各步高度均与视口记录一致，最终 464×2,256 px。页面自滚不计作自动驱动或物理滚轮通过。 |
| A09 失败保护 | 在测试配置中以 `VISTEL_CHROME_BOUNDARY` 分别指定 jump、reverse、repaint、repeated、close。180→1,500、180→0 和全幅重绘均暂停在版本 2，导出前文档 464×789 px。重复列表位移不唯一时保留首帧。目标关闭后报告目标变化并可完成已有 464×609 px 结果。 |
| A10 输出 | 实际长图转普通文档，调用画布右键菜单动作复制并关闭。独立命名剪贴板只写一次。解码 PNG 后按整列位置核对 41 道分隔线的 82 行像素及首尾各 32 行，位置全部相符。未改写通用剪贴板。 |

首次测试的长窗口标题被 Chrome 从中间截短，改用短随机标识。首次面板等待超时未能单独归因，后续复验通过。曾遇到仅枚举可见应用时遗漏自身进程而中止采集，改为在缺少自身 PID 时补查完整应用清单，仍无法排除自身时停止。关窗曾报告无法对齐，修复后校验目标变化原因。常规门禁通过 73 项 SwiftPM、70 项宿主测试，SDK 类型检查通过。保留 3 条既有研究探针长度警告。

2026-12-22 15:52–15:53，用户确认系统弹窗后复测。开发包与测试宿主二进制指纹未变，三项权限预检均允许。测试前后均有 UURemoteServer 整屏顶层窗口。Chrome 主用例再次回退手动，零滚轮事件，10 步页面位移、41 道分隔线、464×2,256 px 输出及关闭结果与上次一致。桌面操作桥接仍未启动。已恢复原路径开发包，未改系统设置。 [复验数据](assets/p5-07-chrome-live.json)

P5-02/06/07/08 仍待核验自动投递与稳定等待、物理滚轮穿透、临时快捷键、实际移窗和系统右键。飞书、Claude GUI 及 Claude 最终复核仍待测或待完成。当次复验时尚未进入 P6。

<a id="p5-08-evidence"></a>
#### 2.7.8 P5-08 长图普通文档与输出

3 项 AppKit 集成测试通过。手动会话经真实拼接引擎把 7 帧 128×800 自造图拼成 128×2480，创建来源为 scrollCapture 的普通文档。调用画布右键菜单“复制并关闭”，剪贴板失败时零写入且保留窗口。导出中裁剪后，较早版本写入 128×2480 PNG，窗口保留。重试写入 120×2400 PNG，仅关闭对应窗口，其他文档仍可见。另测目标丢失信号和无重叠大跳，均暂停在 revision 2，随后可用 128×1080 的结果完成。

生产门禁通过 72 项 SwiftPM、69 项宿主测试，3 条既有探针警告与本次改动无关。R06/R07，A09/A10/A13。 [测试证据](assets/p5-08-output-result.json) · [像素与内存超限](#p5-04-evidence) · [明确放弃](#p5-06-evidence)

使用独立命名剪贴板和 NSMenu 动作。Chrome 实际关窗和由菜单动作触发的真实长图输出见[桌面复验](#p5-07-live)。从系统鼠标右键调起菜单仍待桌面复验，未勾选。验证实现和证据同一提交。P5 退出条件尚未满足，当次复验时尚未进入 P6。

当时用户同意继续 P6。后续已补齐 [P5-08 原生右键](#p7-native-menu)，P5-02/06/07 仍待验。

### 2.8 P6：完成可选恢复与失败保护

- [x] P6-01：实现 SettingsLoad/SettingsDraft 校验及 PinRecoveryStore 唯一串行 owner；恢复默认关闭，设置缺失/损坏/未知 schema 保留恢复区。
- [x] P6-02：实现贴图快照、唯一 PNG blob 编解码、大小/哈希验证；仅保存贴图及当前状态，不保存普通编辑窗口、未完成滚动或 Undo 历史。
- [x] P6-03：实现 current/previous 原子轮换、受限回退、在途引用和 GC；在每个落盘步骤注入失败，仍能解释哪份有效数据可用。
- [x] P6-04：实现显式开关动作、settings generation 与删除授权；重新开启撤销待删除请求，默认 false 不构造删除意图，不删除用户导出文件。
- [x] P6-05：执行 A12 和磁盘/内存异常，覆盖正常退出、强制退出、坏 blob、未知版本、显示器离线映射及清理重试。

完成条件：R09/A12 的开关、重启和损坏边界实测；默认关闭既不恢复也不误删既有数据，开启可还原内容及视口，不承诺未提交编辑或 Undo 历史恢复。

#### 2.8.1 P6-01 设置校验与恢复区保护

在独立临时目录验证默认关闭、无写入读取、设置损坏及新版本保护、字段缺省与非法值、禁止普通写入伪造开关、并发写入只接受一份。保留恢复区哨兵原始字节。删除流程与应用重启在后续增量验证。

SwiftPM 76 项、宿主 70 项、SDK 和生产门禁通过，保留 3 条既有研究探针长度警告。实现与证据同一提交。R09，A12/A13。 [验证记录](assets/p6-01-result.json)

#### 2.8.2 P6-02 贴图快照与原图校验

AppKit 验证仅从打开的 PinWindow 取视口、位置和置顶状态，关闭后排除。普通编辑器和未完成滚动面板不参与。8×8 自造图裁剪后保留原图、当前标注和版本，无 Undo 或 RasterID。验证 PNG 逐字节往返与去重，拒绝路径替换、错尺寸、截断、同长篡改、过期或非 PNG 租约。

SwiftPM 79 项、宿主 71 项、SDK 和生产门禁通过，保留 3 条既有研究探针长度警告。实现与证据同一提交。R09，A12/A13。 [验证记录](assets/p6-02-result.json)

#### 2.8.3 P6-03 恢复清单轮换与故障注入

PNG、current、previous 各自的创建、写入、flush 和 rename 共 12 个注入点逐一失败后原 current 仍可读。另测 current 丢失或损坏回退、未来版本阻止覆盖、空快照、在途写入跨两次轮换仍保留、晚到快照拒绝及解除引用后的回收。此处为文件故障注入，进程退出另验。

SwiftPM 83 项、宿主 71 项、SDK 和生产门禁通过，保留 3 条既有研究探针长度警告。实现与证据同一提交。R09，A12/A13。 [验证记录](assets/p6-03-result.json)

#### 2.8.4 P6-04 恢复开关、删除授权与设置界面

临时目录模拟清理中断、代次重绑定、重新开启、重启重试、设置替换失败及旧快照晚到。默认关闭无删除意图，导出文件字节不变。宿主用 NSButton 动作核对首次保存、关停后保留可见贴图，以及视口、置顶变化防抖与关窗后的末次空清单。

SwiftPM 86 项、宿主 73 项、SDK 和生产门禁通过，保留 3 条既有研究探针长度警告。实现与证据同一提交。R09，A12/A13。 [验证记录](assets/p6-04-result.json)

#### 2.8.5 P6-05 签名包重启、坏图隔离与资源异常

固定身份开发包七次隔离启动。设置缺失、关闭或未来清单时未恢复贴图。已提交的 617×391 pt 贴图在正常退出、SIGKILL 后重启及仅有 previous 时均重新出现，测试数据指纹不变。只强制结束本次测试进程，未模拟断电。宿主核对裁剪、标注、缩放、置顶、版本和空 Undo/Redo，坏图隔离且离线显示器 UUID 映射到主屏。使用注入验证磁盘故障和预算耗尽，目录替换不会误删导出，读与回收重叠复跑 20 次。实体拔屏仍归 A11。

SwiftPM 89 项、宿主 75 项、SDK 和生产门禁通过，保留 3 条既有研究探针长度警告。实现与证据同一提交。R09，A12/A13。 [验证记录](assets/p6-05-result.json)

### 2.9 P7：全量验收、签名与交付

- [ ] P7-01：执行 A01—A14 全矩阵，按 R01—R10 建立结果索引；功能、性能、稳定性和兼容结果分别记录。已补测[真实锁屏与双屏](#p7-dual)。真实中文候选窗、悬停与副屏拔插已复验。还需核对 A11 独立 Space 切换、A01/A03 混合 DPI、左侧或上方排列、跨屏交集导出和跨倍率贴图移窗。已补测 P5 的实际移窗、Chrome 默认自动滚动和零位移回退，见[自动模式独立验收](#p7-chrome-strict)。已验证[兼容模式自动位移、暂停与可能到底](#p7-chrome-compatibility)。[原生右键复制关闭](#p7-native-menu)已复验。[系统暂停热键与软件按行滚轮](#p7-chrome-input)已复验。[实体滚轮穿透](#p7-physical-wheel)已通过。飞书 A07 已做部分实测，Claude 图形客户端 A08 待测。
<a id="p7-inline"></a>
**P7-01 交互改版回归**

<a id="p7-wide-ocr"></a>
2026-12-30，超宽图识别与边缘标注回归（A02、A04）。在 5000×650 px 合成图上，6 行文字都横跨 x = 3584 px。修复前，就地选字和独立窗口的 Vision 分块路径均复制出 12 行，两段间有重复文字和多余换行。修复后两条路径各复测 5 次，均得到 6 行，原文连续出现的 6 组“重复文字”均保留。Vision 仍可能把 `III` 识别为 `I|I`，也会漏掉部分空格。未使用用户截图。

新增 4 项包测试覆盖整行复核、重复词、不同栏与歧义匹配、横跨三块的 7440 px 模拟行。宿主专项 5 项连续 3 轮共 15 次通过。反向拖选跨列中英混排行并复制到独立测试剪贴板，校验选区、插入点顺序与正文。另复测小图编号列表。在 1×、2× 模拟映射下复现 600 px 画面按 0.35 倍显示时图内点逆变换落到排除边界，校验修正后起点仍在图内。宿主验证偏移裁剪下右下角文字提交与撤销、画笔及马赛克拖出画面。未做真实混合倍率跨屏测试。

常规包测试 133 项通过，未启用可选的 PNG 编码预览计时。完整宿主测试 113 项通过，跳过 0 项。生产检查通过，保留 7 条既有警告。SDK 探针仅编译。沿用原开发签名，备份后替换并启动 `/Applications/Snaprill.app`。主程序 SHA-256 前 12 位由 `280780b45fb2` 变为 `8bfb98ec738a`，开发副本与安装包一致。沙盒内复查四份包时均报 `CSSMERR_TP_NOT_TRUSTED`，在本机系统信任环境复核，新旧安装包和开发副本均通过严格验签。录屏、辅助功能和定向事件预检均通过。

本机日志位于 `local-results/interaction.bzauN21l/`，含 `before.log`、`verify-1.log` 至 `verify-5.log`、`target.log`、`package.log`、`gate.log` 和 `summary.json`。旧安装包和开发副本分别保存在此目录的 `installed.previous` 和 `development.previous`。

2026-12-30，失焦与贴图恢复回归（A11、A12）。Swift 包 125 项通过。新增两项在临时目录用稀疏文件模拟 1 GiB 逻辑容量，验证取消快照留下的 PNG 可在下次写入触及上限时回收，上一代清单、当前操作已写图和非恢复文件均保留。备份清单损坏或存在被拒条目时保持原文件并拒绝超额写入。未写满物理磁盘。配额、两代清单、在途读写保护共 5 项另连续复测 5 轮通过。SDK 探针仅编译。

开发包已构建并按原身份验签通过，主程序 SHA-256 前 12 位为 `fffb1b790abc`。新增 4 项宿主测试使用合成图与临时恢复目录，连续 3 轮共 12 次通过。模拟失焦时收起未编辑选区、保留排队标注并可撤销、保留已完成长图及原始缩放。旧快照读取挂起时连续调整视口再退出，确认旧任务结束后仅提交最后一次状态。贴图裁剪排队时退出也能读回最终裁剪。首轮长图用例同步检查背景对象销毁，3 次失败。随后仅调整测试，立即检查背景已离开视图树，再给事件循环最多 1 秒确认弱引用释放。未实际切换其他应用或重测锁屏。日志位于本机 `local-results/data-safety.gG6ni9Hf/` 的 `target.log` 和 `target2.log`。

完整生产检查通过，宿主 108 项全部通过且无跳过，保留原有 7 条规范警告。详见同目录 `gate.log` 和 `summary.json`。已备份应用程序目录和本地开发目录的旧包（主程序 SHA-256 前 12 位为 `250da3154f4a`）。两处新版主程序指纹一致，安装后验签通过，从 `/Applications/Snaprill.app` 启动，录屏、辅助功能及定向事件预检均允许。

2026-12-30，长截图稳定性回归。移动后位置持续未到底、位置交替变化两种场景在修复前均复现继续自动投递的错误决策。修复后 Swift 包 123 项通过，新增 8 项覆盖停滞回退、重新移动、手动拼接和已提交图保留、输出注册与启动失败、停止失败保护、显式重试及虚拟时钟触发准备、首帧与运行中超时。8 项新增包用例另连续复测 5 轮均通过。故障注入使用合成输入和替身，真实系统流异常未实测。

在 macOS 27.2.1、arm64、Xcode 27.3 上，新增宿主用例模拟首次启动失败，验证保留预览、显式点击「继续」、重开新批次、完成并关闭面板，连续 3 次通过。生产检查通过，宿主 104 项全部通过且无跳过，SDK 探针仅编译。保留原有 7 条规范警告，其中两个已有长度警告的测试文件增加了同一面板的重试用例和故障开关，未改变生产文件阈值。已备份旧包并安装同签名开发包，可执行文件 SHA-256 前 12 位为 `250da3154f4a`，验签通过，应用程序目录启动正常，录屏、辅助功能、定向事件预检通过。日志位于本机 `local-results/scroll-stability.ibLyTM5F/` 下的 `red.log`、`repeat-1.log` 至 `repeat-5.log`、`target.log`、`gate.log`、`sdk.log` 与 `development.log`。本轮未操作真实第三方客户端，不改变 A06—A08 的实机验收结论。

<a id="p7-mixed-review"></a>
2026-12-30，A04 混排小图复核。1012×546 五行合成图首轮把第三行 `and` 识别为 `ana`、第五行“笺”识别为“箋”。两倍复核读对两处，原先整图只允许改一个小写字母，两处修正一起被丢弃。改为逐行匹配并核对重复词组后，后台通过就地识别适配器和原图选区逻辑连续测试，修复前 10 次均失败，修复后 10 次均通过。核对了编号、词组、行尾数字、三行拖选和内存归还。115 项包测试通过，新增 4 项覆盖分段变化、坐标保留、错行、繁简字证据不足和多处差异回退。保留原宿主断言。

同一台 arm64 Mac（macOS 27.2.1、Xcode 27.3）上，原混排宿主用例连续运行 3 次均通过，随后生产检查通过，宿主 103 项零失败。SDK 编译探针通过，保留 7 条既有规范警告。已备份旧包并安装同签名开发版，可执行文件 SHA-256 前 12 位为 `112d6a3213f6`，验签通过。录屏、辅助功能与定向事件权限预检通过，已从应用程序目录启动。合成样图结果不代表其他字体或多栏版式均能识别。复测日志在本机 `local-results/ocr-mixed.HNKH7vJo/` 下的 `baseline`、`final-check`、`target.log`、`gate.log` 和 `sdk.log`。

2026-12-29 追加复验。arm64、macOS 27.2.1、Xcode 27.3，安装版可执行文件 SHA-256 前 12 位为 `5e43bbf192fd`。包测试 111 项通过，包括固定区域边缘轻微变化、短暂布局错位不重复投递和持续错位保护。宿主测试 103 项通过 102 项，仍有下述混排 OCR 识别失败。宿主以合成输入核对松手后不再吸附、框选和编辑窗口身份不变、预览仅含图片与三个按钮、普通按键暂停及暂停后 Esc 清理。Esc 改为直接退出，确认设置只用于关闭按钮。已验签并从应用程序目录启动，三项权限预检通过。实体键盘、真实页面滚动及肉眼闪屏仍需实际验收。日志在本机 `local-results/minimal-gate.log`、`local-results/minimal-sdk.log`、`local-results/minimal.Mz1nktoN/build.log`。

2026-12-29，在 macOS 27.2.1、arm64、Xcode 27.3 上复核交互更新。基于 `1c9882a` 的本地开发包可执行文件 SHA-256 前 12 位为 `2c9342fd1d77`。包测试 109 项通过，覆盖旧设置升级、冲突校验、手动接管后停止自动投递及保留原帧流。宿主 102 项通过 101 项，覆盖 Esc 一次退出、设置保存、前台目标自动请求和手动回退。`OCRMappingTests.testInlineMixedListKeepsNumberedLinesAndOriginalCoordinates` 仍有混排识别偏差，完整工程检查未通过。

SDK 编译、签名和安装副本指纹校验通过，启动后录屏、辅助功能与定向事件预检均为允许。原始日志位于本机忽略目录下的 `local-results/interaction-gate.log`、`local-results/interaction-sdk.log` 和 `local-results/interaction.n765mOsq/build.log`。实际 F1 与组合键、勾选后重启、松手闪屏、飞书自动启动与实体滚轮接管仍待人工验收。下列旧版实测按当时交互解释。

原 2.9.1—2.9.13 证据只覆盖原路径。按用户确认的交互稿，在继续发行工作前依次执行下列增量，沿用第七节完成定义。涉及统一入口的 A01—A06、A09—A11 重新取证。

- [ ] P7-01a（R01、R02、R08）：统一入口，悬停选窗、桌面选屏、拖动框选，松手就地编辑且不闪屏。验证默认 F1、自定义与冲突回退、Esc 直接退出及关闭按钮不再提示跨启动保留。验证移动、缩放边框、浮栏避让与拖动、撤销和取消清理。
- [ ] P7-01b（R03—R05、R07）：原图 OCR 跨行选字及复制，截图双击成功才关闭，写入失败或版本改变保留。验证贴图独立不透明度、输出不变、贴图双击缩放。
- [ ] P7-01c（R06、R08）：复用选区一键自动开始，核对预览位置及底部三个按钮，验证普通按键暂停、暂停时 Esc 直接退出、主动滚动接管不断拼、继续自动滚动、暂停、完成后标注、放弃回退、遮挡保护和短提示。固定开发身份打包并复核权限与桌面行为。

2026-12-28，[交互改版实测记录](assets/acceptance/0.1.0-1-p7-inline/manifest.json)覆盖三个增量。Swift 包 100 项、应用宿主 86 项通过，SDK 编译通过。宿主覆盖单帧重选、浮栏布局、图上跨行选字、双击复制成功与失败、贴图不透明度和滚动控制条。开发包已备份、替换并核验固定签名、名称与 bundle ID。正常启动时录屏、辅助功能和定向事件预检均通过。

首轮开发包在 Chrome 自造页上观察到选窗、调整边框、原位标注和长截图控制条，未完成滚动。原生 OCR 拖选未成功，改用图上文字坐标后宿主复验通过。后续实际采集遇到 macOS 额外的直接访问授权提示。用户确认允许后已继续实测，见下文。

2026-12-28 追加复验。签名开发版在 Chrome 访客窗口成功吸附、框选并拖动浮栏。双击关闭后在本地页解码出 2024×1092 px PNG，与选区一致。贴图从 100% 调至 40% 后仍可双击缩放和还原。带箭头启动长截图后放弃，原选区和箭头保留，可撤销、Esc 重选及 ⌘A 全屏。图上拖选三行高亮且可复制，但两个编号单独成行。桌面桥接未能让长截图进入目标前台。

已修正同行编号复制和前台交接，Swift 包 100 项和应用宿主 88 项通过，SDK 编译通过。离线 1×、2× 五行列表分别识别出 8、10 块，均复制为五行。正反拖选均为相同三行。1× 第五行仍有英文误识别（and → ana），不作逐字准确率结论。原路径开发包已重新签名并验签。单独的签名 Chrome 宿主首次报告目标变化，第二次在 180 pt 页面位移后因对齐不确定而暂停。随后开发版截图观察到系统授权提示覆盖测试页，未认定为中断原因。详见[各次结果和复现条件](assets/acceptance/0.1.0-1-p7-inline/manifest.json)。以上三项保留未勾选状态。

用户再次允许后，在同一签名宿主复验。默认定向滚动两次无位移后转手动，样例十次移动的拼接高度全部正确。兼容模式首次在固定位置等待目标超时，调整自造窗口初始位置以匹配静止指针后通过。系统暂停热键生效时网页停在 426 pt，恢复后滚至 1647 pt。两条路径的解码结果均为 928×4512 px，分隔线、固定区、复制次数和关闭行为符合预期。这些结果只覆盖隔离样例的签名宿主。

2026-12-29，开发包在 2× 浅蓝色自造列表上拖选三行，原生菜单粘贴后仍为三行，编号与正文间使用空格。发现文字标注框 ⌘V 没有粘贴，按文本第一响应者补齐全选、剪切、粘贴、撤销和重做。

修复后从真实截图复制三行、⌘V 粘贴、⌘A 替换、双击退出均通过。开发包用自造列表复验长图，开始时高度 1048 px，移动 120 pt 后增长到 1288 px。继续移动 140 pt 后暂停，完成已拼部分仍能画框、保留箭头和退回短图。此时发现角标仍显示 1048 px，已改为使用当前输出尺寸。

首次修正角标高度的版本通过 100 项 Swift 包测试和 90 项宿主测试，包含长图角标、裁剪与撤销。2× 重复列表首次移动 92 pt 后，524 pt 和 816 pt 两种高度的选区均触发对齐保护。两次单步 120 pt 重试中，样例未实际获得前台，未产生有效位移。

2026-12-29，[重复列表与尺寸复验](assets/acceptance/0.1.0-1-p7-inline/manifest.json)覆盖 R02、R06、R08 和 A06、A09、A10、A13 的部分路径。实际位移 184 px 的候选仅有 17/34 处精确匹配。对两帧有效边缘的微小亮度差做[二次核对](../02-domains/20261210-scroll-capture.md)，复验得到 33/34，保留精确投票、分区和歧义保护。

- 同源签名宿主用真实采集链路截取自造编号列表。两种选区均连续增长 6 次，累计 540 pt。高度从 1048、1632 px 增至 2128、2712 px。修正角标多余的小数位后，实际绘制的宽高与解码 PNG 分别为 1792×2128、1792×2712 px。另有裁剪与撤销测试。
- Chrome 159 自造页的重复、跳跃、反向、重绘、移窗和关窗 6 项保护均通过。完全重复的列表保留首帧。默认定向投递两次无位移后回退手动。兼容模式单独开启，指针进入选区后暂停热键、恢复、复制并关闭通过，两条路径均解码为 928×4512 px。
- Swift 包 102 项、应用宿主 90 项、生产检查及 SDK 编译通过。独立开发包备份替换后严格验签通过，正常启动录屏、辅助功能及定向事件预检通过。桌面专项使用签名测试宿主。以上交互及拼接改动已随 `0dbcca5` 提交并推送。

2026-12-29，基于 `0dbcca5` 继续复验，[本轮记录](assets/acceptance/0.1.0-1-p7-inline/manifest.json) 中的 `follow_up` 对应已提交并推送的 `6eaea2f`。

- 浮栏把手图标拦截事件、调色板压住选区、靠下的选区角标被覆盖均已复现并修正。宿主通过窗口派发拖动事件，核对把手、浮栏位置及复制按钮命中。编辑器不再在布局过程中强制滚动视图重复布局。
- 混排自造图经就地识字入口复验。五行编号、中文、英文短语和末尾数字相符，原坐标跨行选择通过。小图二次核对只替换符合条件的单个小写字母，保留原分行与选字位置。未推定其他内容的识别准确率。
- Chrome 159 默认定向投递无位移时显示「已切换到手动」。手动时勾选兼容模式只暂停，须再点「自动继续」。独立样例验证勾选后未投递滚轮，明确继续后滚至 1647 pt，复制并关闭，解码 928×4512 px，164 行分隔线及 128 行固定区域符合预期。兼容模式默认关闭，原定向投递限制仍在。
- Swift 包 102 项、应用宿主 94 项、SDK 编译和生产检查通过。固定签名另跑上述范围的 15 项宿主测试和独立 Chrome 场景，均通过。独立应用已备份替换、验签和启动。正常启动录屏、辅助功能、定向事件预检通过。
- 签名测试日志出现 Metal 的 `MDB_MAP_FULL`。编辑器专项复测未再出现递归布局警告，但独立 Chrome 测试进程在测试页就绪前仍有一次 AppKit 布局警告。正常启动开发包时未观察到这两种警告，保留跟踪。当前交互矩阵仍缺真实中文候选窗及悬停、桌面中断和此前延期设备与客户端。P7-01a 至 P7-01c 保持未勾选。

**P7 后续工作**

- [ ] P7-02：在固定样例和设备上测量第四节指标与契约资源上限，观察 100 次开关后的窗口/lease/队列及 RSS；最低 macOS 14.4 与不同 DPI 设备另有证据。见[本机量测和缺口](#p7-02-evidence)及[2× 长图与 OCR 复测](#p7-input-performance)。
- [ ] P7-03：确定正式名称、bundle ID、签名团队和源码/图标许可；开发/发行身份分离，重建/升级不反复改变已发行身份。见[开发身份复验与发行缺口](#p7-03-evidence)。
- [ ] P7-04：完成 Developer ID、Hardened Runtime、公证和 DMG；包带版本/构建号/commit/校验和，解包后身份与实际运行进程一致。
- [ ] P7-05：在干净账户及第二台支持机器验证安装、本人授权、启动、退出、升级、同 schema 回退和未知 schema 保护；不迁移旧授权/激活。
- [ ] P7-06：从干净 Git checkout 重建检查与产物；同步当前文档/兼容说明/已知问题，移除失效临时路径，交付安装包和对应源码版本。

完成条件：满足第七节发布完成定义；有支持设备未测、必需功能缺失或影响数据/系统输入的未解决问题时，不标完整发布完成。

<a id="p7-01-evidence"></a>
#### 2.9.1 P7-01 首轮回归

2026-12-22 用户确认剩余桌面场景保留待测，继续 P7-02。正式发行证书及依赖它的发行验证暂缓，原发布标准不变。

[本轮环境、日志指纹和测试索引](assets/p7-01-matrix.json) · [场景结果](#acceptance) · [需求追踪](#definition-of-done)

- 功能。基于 1941e64，89 项 SwiftPM、76 项宿主、SDK 与生产门禁通过，保留 3 条既有研究探针长度警告。宿主用例中需要另行开启的桌面分支不据此判通过。另用生产 HotkeyService 在同一进程短暂注册 Ctrl+Option+P 两次，首次成功、冲突被拒，注销后重试成功，最终注销。未投递按键。P7-01 未勾选。
- 稳定性。独立宿主每轮用 2×2 自造图打开编辑器、转贴图、交替 10% 与 800% 缩放、切换置顶再关闭。连续 100 次登记清零、可见窗口回到基线、原文档不可读、全额 512 MiB 图像预算可再次预留。结束后弱引用检查没有残留窗体、菜单或视图。没有发送系统键鼠输入。
- 性能。每十次采样一次。XCTest 持续等待时 RSS 从约 121 MiB 升至约 175 MiB，引用树显示外层自动释放池仍持有已关闭的窗口。改为按主循环排空临时对象，独立复测从约 113 MiB 到 110 MiB。仅调整测试。采集引用树时一次关闭用时 1.99 秒，超过 1 秒，未采集时按原阈值复测通过。正式性能和最低系统测试仍待 P7-02。
- 兼容性。当前为 macOS 27.3、M4、16 GiB、单屏 1920×1080、1×。仍检测到 UURemoteServer 整屏顶层窗口。只查询已安装客户端及签名身份数量，未启动客户端或修改授权。开发身份 1 个，Developer ID Application 发行身份 0 个。Claude 最终复核仍未完成。

#### 2.9.2 P7-02 恢复区硬上限

资源核查发现 P6 清单阈值为 32 MiB，原图缺少 1 GiB 总量检查。已按契约第七节限制为 16 MiB 和 1 GiB。临时目录按文件逻辑字节数测试上限及多 1 字节，计入在途及备份原图，重复图不重复计费。超额拒绝新增、保留原图租约和有效清单，应用显示容量提示。未写满系统磁盘。91 项 SwiftPM、76 项宿主测试、生产门禁和 SDK 通过，保留 3 条既有研究探针长度警告。实现与证据同次提交。R09，A12/A13。 [容量记录](assets/p7-02-capacity.json)

<a id="p7-02-evidence"></a>
#### 2.9.3 P7-02 本机性能与资源

2026-12-30，编码并发与常驻资源专项。SwiftPM Debug 下单独设置 `SNAPRILL_ENCODING_TRIAL=1` 并筛选 `previewLatencyDuringPNGEncoding`。每组 7 次，启动 4000×3000 纯白 PNG 编码后等待 20 ms，再请求另一份 640×480 文档的 320 px 预览。耗时从提交预览请求开始，到取得栅格为止，不包含窗口显示。两组基线中位数为 53.24 和 58.42 ms，分离编码后首轮 0.17 ms、最终复测 0.81 ms，后两组最大值均小于 1 ms。各次 PNG 均为 216,552 字节。小样本用于定位串行等待，不代替端到端性能验收。

按进程抽样，基线复测与最终复测的测试进程 RSS 采样峰值分别为 86.59、86.52 MiB。192 MiB 是单次编码输出的预留上限，虚拟地址空间包含进程其他映射，不能据此推算实际驻留或归因于单个缓冲区。保留现有预留上限。

常规包测试 129 项通过，上述可选计时用例单独执行。4 项新增回归另连续 5 轮通过，覆盖 15,000 次临时所有者关闭且保留迟到令牌拒绝、2,000 个标注及 100 步撤销、挂起编码期间预览与关闭、工作区观察器 100 次启停及省略 stop 的析构清理。该次构建按管线和文档生命周期分别保留已关闭文档 UUID、可重试编辑回执。后续改为只登记活跃文档并限定未确认回执数量。SDK 探针仅编译。日志位于本机 `local-results/perf.M4mKtywT/` 的 `baseline.log`、`memory0.log`、`after.log`、`final.log`、对应的 `-ps.log`、`package.log` 及 `repeat-1.log` 至 `repeat-5.log`。

性能优化开发包已构建并按原身份验签，主程序 SHA-256 前 12 位为 `280780b45fb2`。导出专项共 3 项，连续 3 轮全部通过。每轮使用独立测试剪贴板，50 次连续复制及一次写入失败后均只保留仍可重试的导出回执。并发重复请求仅写入一次，复制后关闭窗口仍能重放原请求的结果。见同目录 `target.log`。

完整生产检查通过，109 项宿主测试均通过且无跳过，保留 7 条既有规范警告。见同目录 `gate.log`、`summary.json`。已备份应用程序和开发目录内的旧包（主程序 SHA-256 前 12 位为 `fffb1b790abc`），两处新包主程序指纹一致。`/Applications/Snaprill.app` 验签并启动成功，录屏、辅助功能和定向事件预检均通过。本轮未复测跨设备表现，P7-02 保持待验收。

2026-12-22，M4、16 GiB、macOS 27.3、单外屏 1920×1080、1×，固定开发签名 Debug 宿主。每组预热 5 次，常规延迟取其后 30 次，长图面板取其后 100 次。使用第 4 节原阈值。 [构建、输入指纹和命令](assets/acceptance/0.1.0-1-p7-02/manifest.json) · [原始样本和统计](assets/acceptance/0.1.0-1-p7-02/samples.json) · [逐帧计时](assets/acceptance/0.1.0-1-p7-02/frames.csv)

| 测量范围 | 本机结果 | 限制 |
| --- | --- | --- |
| 已授权全屏采集至可编辑 | p95 95.33 ms，关闭最慢 16.83 ms | 自造背景，未保存屏幕图像 |
| 4K 单图标注拖动与缩放 | 复测三轮各 30 秒，主线程耗时 p95 为 0.95、0.86、0.78 ms。第三轮有一帧 19.04 ms | 直接调用画布事件，含主动等待的帧起点间隔 p95 约 18.8 ms。首次 Instruments 录制保存失败，复测保存成功，但卡顿及帧生命周期表为空。实际显示卡顿待测 |
| 长图首帧、增长和关闭 | 最后一组最大耗时分别为 120.21、221.80、151.48 ms。第二帧送入至观察到提交 p95 61.59 ms | 合成帧送入实际控制器，独立测量提交至面板预览。客户端与物理滚轮仍待测 |
| 2 Mpx 中英混排 OCR | 新建文档识别到可选字 p95 307.33 ms，取消 UI 最慢 2.47 ms | 不复用应用识别结果，系统缓存未知。日志有系统服务连接提示，测试检查文本结果与选择视图 |
| 长图资源 | 取消后每次会话窗口、图像租约和计费均为零，流已停止，识别队列空闲。关闭后 RSS 首末十次中位数约 97.95 和 100.00 MiB，100 次中有 10 次回落 | 采样峰值 100.16 MiB。增长后采到 3 个租约及 962,560 字节，无法据此确定进程全程峰值 |

首次长图 105 轮跑完，随后复测第 5 次打开时等待面板超时。原控制器先显示面板再接收初始状态，存在启动操作被忽略的时间窗。改为先应用进度再显示，加入首个可见状态断言。未放宽超时，修复后三组各 105 轮均通过。记录按运行独立保存。

OCR 对照使用同一张 2 Mpx 图和两个独立进程。首次两组 RSS 均上升，改为每次主循环排空临时对象后复验。未识别与识别组各 30 次的开窗 RSS 中位数为 144.58 与 232.47 MiB，图像计费中位数均为 8,000,000 字节。另跑 105 次识别，去掉预热后关闭时 RSS 首末十轮中位数从 215.16 升到 346.73 MiB，第 80 和第 100 轮分别为 346.34 和 346.80 MiB。每轮窗口登记、计费与租约归零，队列空闲。静置 3 秒后跟踪的窗口、识别协调器、选择视图及结果弱引用清零，RSS 仍为 337.86 MiB。保留高驻留观察，系统框架与其他进程开销尚未单独归因。

资源边界新增 5 项，覆盖 20 张文档、2,000 个标注、合计 100 步撤销重做、4,000 万像素、60,000 px 边长、192 MiB 编码输入及 512 MiB 预留拒绝。预留测试未分配等量物理内存。96 项 SwiftPM、76 项常规宿主、生产门禁及 SDK 编译探针通过，保留 3 条既有研究探针长度警告。独立开发包已备份更新，固定签名、名称和开发标识一致，三项权限预检均允许。

macOS 14.4 实机、不同 DPI 设备、在途工作缓冲峰值、SDK 内存归因及实际显示卡顿仍缺证据。P7-02 保持未勾选。P7-01 的桌面待测范围不变。

<a id="p7-03-evidence"></a>
#### 2.9.4 P7-03 开发身份与许可清点

本机按 13fbe4e 建立独立干净 Git 副本，构建前后均无工作树改动。文档、SDK 编译和 96 项 SwiftPM 测试通过。Debug 重建包用已固定的开发证书签名，与原路径运行的屏笺逐项比对。两者均为 Snaprill.app、屏笺、`local.snaprill.screenpin.development`、0.1.0（1），团队、叶证书和指定要求相同，严格验签及 Hardened Runtime 核对通过。副本未启动，未替换运行中的应用。常规宿主测试见 P7-02，未在副本重复执行。 [开发包核对与依赖记录](assets/p7-03-development-inventory.json)

生产源码共 133 个 Swift 文件。工程引用本地 ScreenPinKit，SwiftPM 未声明外部包，开发包 41 条动态链接均指向系统路径。菜单栏和工具栏调用系统符号。当前仓库未见独立应用图标或分发许可文件。该次检查时 Debug 与 Release 均使用开发标识，后续配置见[双配置构建检查](#p7-release-preview)。保留现有开发身份，正式名称、发行标识、团队及源码和图标许可仍需发行前确定。P7-03 未勾选。按用户要求暂缓正式发行证书，未进行公证、安装、升级或回退，开发副本重建不能作为发行产物验收。

<a id="p7-chrome-2x"></a>
#### 2.9.5 P7-01 远程结束后的长图回归

2026-12-22，单屏 2048×1152 pt、4096×2304 px、2×，Chrome 159.0.8154.108 隔离自造页。签名测试宿主录屏、辅助功能和事件投递预检均允许。远程整屏层已消失。 [运行记录、失败与复验](assets/p7-01-chrome-2x.json)

- A06、A10 部分通过。手动面板暂停 5 秒再恢复。自动绑定为空，页面按测试信号自行移动 10 次，滚轮计数始终为零。928×4512 px PNG 的 41 道分隔线共 164 行及首尾共 128 行位置正确，菜单动作向命名剪贴板写入一次并关窗。桌面操作桥接启动失败，物理滚轮、临时快捷键与系统右键待测。
- A09 的 6 项隔离场景均有通过记录。新增 move，测试页窗口向右平移 80 pt，PID、窗口号、尺寸及页面读数不变，屏笺以目标变化暂停并保留 928×1328 px。关窗保留 928×1218 px。跳动、反向和全幅重绘保留版本 2，重复列表保留首帧。首次主用例目标变化后超时，原样重测通过回退。测试页改为连续 5 次读数稳定后绑定，关窗用例有一次启动超时，同版重跑通过。
- 诊断副本先记录到通知中心和程序坞两个整屏层。之后仅程序坞层仍在窗口列表前方，AppKit 可见窗口中有 Chrome 而无该层，25 个命中点和中心 AX 焦点均指向测试窗口。保留原始阻断记录。常规 96 项 SwiftPM、76 项宿主、SDK 编译及生产门禁通过，3 条既有研究探针长度警告。

<a id="p7-chrome-delivery"></a>
#### 2.9.6 P7-01 Chrome 定向投递与零位移回退

同一台 2× 开发机、Chrome 159.0.8154.108。程序坞整屏层与 AppKit 可见清单冲突时，增加系统身份、整屏几何、目标可见和九点命中复核。其余遮挡仍拒绝自动输入。签名宿主确认原目标窗口后才调用投递。 [逐轮记录与输入指纹](assets/p7-01-chrome-delivery.json) · [目标规则](../02-domains/20261210-scroll-capture.md#target)

初次目标变化保护退出，之后进入定向驱动但独立验帧报对齐不唯一。诊断时 Chrome 的位移与滚轮计数均为零，取样列 406 个亮度值中 57 个相差 1 级。改用独立 BGRA 样本后该列一致，原逐行比较曾使观察超过 1.2 秒。改用按行距定位并精确比较像素字节，保持对齐阈值、200 ms 稳定期和 1.2 秒时限。

最终两组分别耗时 952/933 ms 和 972/940 ms，每组两次定向投递调用。两次均独立验证零位移，首帧版本保持 1，随后回退手动，不判到底。Chrome 页面滚轮计数始终为零。两组手动回退后均由测试页自行移动 10 步，928×4512 px PNG 逐行校验和单次复制关闭通过。中间复跑 A09 全部 6 项通过。98 项 SwiftPM、76 项宿主、生产门禁及 SDK 编译通过，保留 3 条既有研究探针警告。

A06 自动滚动受限。尚无 Chrome 接收并完成自动位移、动态校准和自动到底的通过证据。真实 AX 滚动动作、实体滚轮、临时热键、系统右键及其余延期项仍待测。P5-02、P5-06 至 P5-08、P7-01 保持未勾选。独立开发包已按固定签名更新，未更改名称或开发标识。

<a id="p7-chrome-strict"></a>
#### 2.9.7 P7-01 Chrome 自动模式独立验收

2026-12-26 在 2× 单屏复测 Chrome 159.0.8154.108。使用[原签名宿主流程](#p7-chrome-delivery)，在主用例的测试环境中加 `SCREENPIN_CHROME_REQUIRE_AUTO=1`。窗口与页面读数连续稳定 15 次再绑定。严格分支遇到手动回退立即失败，不触发页面自行移动。自动成功还须在页面已有位移、尚未到底时暂停 5 秒，复核位置与滚轮计数、恢复、结束原因、图高和解码后的分隔线。 [运行记录与指纹](assets/p7-01-chrome-strict.json)

- A06 自动失败。预检三项允许，前台和窗口绑定通过。两次进程定向投递后，页面滚轮和偏移量都为零，独立验帧保持版本 1，严格分支报 `chromeAutoRequired`。诊断副本中，按行滚动与连续像素滚动也未收到页面事件。Chrome 没有暴露 AXScrollDown。对可见行执行 AXScrollToVisible 未移动，对底部部分可见的行则移动了 299 pt，超过扣除固定头尾后允许的半屏位移，对齐保护拒绝追加。没有把这些试验驱动加入开发包。
- 另行运行原回退分支，页面自行移动 10 步。928×4512 px PNG 的 41 道分隔线、固定头尾、复制一次和关窗通过。A09 移窗、关窗、跳动、反向、重绘和重复列表全部复验通过。实体滚轮、系统热键和原生右键仍待测，P7-01 保持未勾选。

本轮 98 项 SwiftPM 和 SDK 编译通过。生产门禁两次未通过，每次宿主 64 项通过、12 项 OCR 失败。固定签名宿主单独复现空图分析超时和后续忙，日志有图像分析服务连接中断，原因待查。没有更改 OCR 或验收阈值。独立候选包签名、名称和开发标识与原包一致，录屏、辅助功能和事件投递预检均允许。保留原包并恢复运行。

2026-12-29，基于 `6eaea2f` 复测 Chrome 159.0.8154.108，M4、单屏 2×，使用原固定开发签名。[运行数据及指纹](assets/acceptance/0.1.0-1-p7-inline/manifest.json)见 `ocr_and_chrome`。

- 改动前严格分支失败。原始像素滚轮、附带指针下窗口字段、附带 pid 和时间戳、连续滚动、离散按行五组均在两次投递后保持 0 pt、0 次页面滚轮。原控制条回退可用，测试页自行位移也可拼接，均不计自动通过。
- 在独立 AppKit 接收进程中，普通定向滚轮到达进程时窗口编号为 0。指定窗口后，沿用全局坐标的事件到达窗口但未命中内容视图，两组 Chrome 对照仍然失败。以窗口左上角为原点构造滚轮后，接收视图命中预期位置。该实验只观察自建接收进程，Chrome 结果以测试页面和拼接像素为准。
- 正式工程[定向驱动](../02-domains/20261210-scroll-capture.md#target)绑定网页并校验窗口编号与局部坐标。签名宿主以 `SCREENPIN_CHROME_REQUIRE_AUTO=1` 运行，兼容模式关闭。第 2 次滚动后在 426 pt 暂停 5 秒，偏移与滚轮计数均未变化。恢复后第 8 次到达 1647 pt，第 11 次报告可能到底。全程无页面自行移动。输出解码 928×4512 px，164 行分隔线及 128 行固定区域匹配，复制一次并关闭。
- 新增 `SCREENPIN_CHROME_INPUT=recover` 控制条回归。为复现网页忽略事件，仅在此测试入口截住定向滚轮。核对首帧保留、回退手动、勾选后暂停且未发送系统滚轮。再点自动继续，兼容模式滚至末尾，输出相同。该分支与改动前真实零位移分开计证。
- 控制条补测用独立测试副本，核对生产源码与门禁指纹相同。首次运行出现 macOS 屏幕访问确认，三项中断。用户点允许后复跑，未勾选兼容模式的控制条从启动到输出通过。移窗夹具第一次重试未等到页面回报首轮即读取位置，触发 `chromeMove` 失败。等待页面确认首个滚轮后再移动窗口 80 pt 或关窗，两项均因目标变化暂停，保留原已提交帧，650 ms 后投递计数仍为 1。
- 本轮 Swift 包 102 项、应用宿主 97 项、固定签名专项 20 项均通过。生产检查无错误，保留 3 条既有探针长度警告。SDK 只编译。独立开发包已备份、原路径替换、严格验签并启动。正常启动录屏、辅助功能、定向投递预检均允许。直接从终端调用可执行文件时后两项仍为否。实测滚动和 OCR 内存取自固定签名测试宿主。
- 此次不覆盖实际 AXScrollDown、混合 DPI、其他 Chrome 版本或所有网页。P5-02、P5-07 与 P7-01 仍保留未验证范围，延期客户端、设备和 Claude 复核不变。

<a id="p7-chrome-compatibility"></a>
#### 2.9.8 P7-01 Chrome 可选兼容模式

2026-12-26，用户同意新增默认关闭的[系统滚轮模式](../02-domains/20261210-scroll-capture.md#target)。在原固定签名宿主、隔离 Chrome 自造页面主用例中增加 `SCREENPIN_CHROME_COMPATIBILITY=1`，强制要求自动成功。增加 `SCREENPIN_CHROME_PANEL=1` 则从非激活控制条验证。只调整测试窗口的初始位置，未移动实际鼠标。 [测试数据、命令与指纹](assets/acceptance/0.1.0-1-p7-chrome/manifest.json)

- 首次指针在选区外，绑定为空，页面滚轮计数为 0，严格分支失败。改为让独立窗口覆盖指针。自动分支第 2 步后暂停 5 秒，前后均为 426 pt、2 次滚轮。第 8 步到达 1647 pt，继续 3 次验证零位移，报告可能到底。未走页面自行移动分支。
- 控制条单独测试从未勾选开始，使用控件动作勾选和点击，保持 Chrome 前台。11 次滚轮后自动结束。自动和控制条两条路径均输出 928×4512 px，解码后 41 道分隔线和固定头尾位置正确，复制一次并关闭。控制条动作测试未使用实体鼠标。默认定向投递仍受限，未放宽对齐条件。系统滚轮投递与窗口切换之间仍存在竞态。

<a id="p7-ocr-startup"></a>
#### 2.9.9 P7-01 图像分析冷启动与空图

使用独立合成白图测得 Vision 首次请求 16.700 秒，第二次 0.028 秒。新进程调换顺序后，VisionKit 首次 0.086 秒，Vision 首次 0.139 秒。改动前签名宿主复跑 16 项 OCR 已通过，仍有系统服务连接中断消息。首次初始化延迟可超过 10 秒，尚未证明日志中的连接中断是根因。 [运行证据](assets/acceptance/0.1.0-1-p7-chrome/manifest.json)

按[空图规则](../02-domains/20261210-text-selection.md)消除全图同色时对系统识别的依赖。另用非纯色双灰阶空图验证真实识别，持续保留 SDK 超时、取消和晚到结果占位保护。非纯色输入仍可能遇到系统冷启动超时。

<a id="p7-native-menu"></a>
#### 2.9.10 P5-08、A10 长图原生右键复验

在 2.9.8 控制条用例中另加 `SCREENPIN_CHROME_CONTEXT_MENU=1`，该分支只等待操作，75 秒无结果即失败。经桌面操作桥接在自造长图上右键，确认原生上下文菜单出现，再选择“复制并关闭”。宿主没有直接调用菜单动作。独立命名剪贴板写入 1 次，窗口关闭，解码 928×4512 px PNG，164 行分隔线与 128 行固定区域符合预期。结合[失败、并发编辑和部分结果](#p5-08-evidence)完成 A10。 [结果索引](assets/acceptance/0.1.0-1-p7-chrome/manifest.json)

本次最终开发版 0.1.0 (1) 沿用原开发证书、名称、开发标识与运行路径，备份旧包后启动新版。严格验签及录屏、辅助功能和事件投递预检通过。100 项 SwiftPM、79 项宿主、生产门禁与 SDK 编译探针通过，保留 3 条既有研究探针长度警告。桌面分支单独执行。当时实体滚轮和系统暂停热键仍待测，未将兼容模式列为默认驱动成功。

<a id="p7-chrome-input"></a>
#### 2.9.11 P7-01 系统暂停热键与手动滚动

2026-12-26，固定开发签名 Debug 宿主，Chrome 159 独立配置与本地自造页面，单屏 2×。本轮更新测试，独立开发版验签通过，可执行文件指纹与 2.9.10 一致，测试后已按原路径恢复运行。兼容模式仍默认关闭。[命令、逐次观测与指纹](assets/acceptance/0.1.0-1-p7-input/manifest.json)

- A06、A13。测试合成 Ctrl+Option+P 送入系统，由实际注册的暂停热键触发用户暂停。确认 Chrome 已收两次滚动后触发，5 秒内投递数与接收数均为 2，页面位移保持 426 pt，已拼版本保持 2。暂停与完成后均可重新注册，运行中和恢复后重复注册被拒。
- 在途事件单独复测。首次观察到暂停后接收数从 1 增至 2。复验记录按键前已投递两次，第 2 次在暂停后 500 ms 内被页面报告。按键起未新增投递，收齐后另观察满 5 秒，页面与版本稳定。两种时序恢复后均滚至 1,647 pt，结束原因为可能到底。928×4,512 px 图片的 41 道分隔线、固定头尾、PNG 解码、一次复制及关闭通过。
- A06 手动模式。自动驱动投递为零，独立测试代码合成一次按行滚轮，Chrome 收到一次，位移 80 pt，图高由 1,218 增至 1,378 px。
- 实体滚轮当时按用户要求保留待测。专用 `SCREENPIN_CHROME_INPUT=external` 分支只等待外部输入，限时 60 秒。首次在约 34 秒时失去测试窗口绑定，第二次等待 60 秒超时，均停留在首帧。两次均未确认实体输入。补充页面事件计数和位移日志后，软件按行回归首次失去窗口绑定，在投递前停止，重开后复验通过。后续见[实体滚轮复验](#p7-physical-wheel)。
- 早期合成抬键仍带修饰位，后续输入保护拒绝继续。已在隔离测试中释放残留状态，测试补齐抬键，复验 HID、合并会话与 AppKit 均无 Control/Option 残留。生产门禁、100 项 SwiftPM、79 项常规宿主及 SDK 编译探针通过，保留 3 条既有研究探针警告。桌面用例独立运行。

<a id="p7-input-performance"></a>
#### 2.9.12 P7-02 单屏 2× 长图与 OCR 复测

同一台 M4、16 GiB、macOS 27.3、2048×1152 pt，固定签名 Debug 性能宿主。各组剔除前 5 轮预热，按第 4 节计算。[含预热的原始样本](assets/acceptance/0.1.0-1-p7-input/samples.json) · [统计与环境](assets/acceptance/0.1.0-1-p7-input/manifest.json)

| 范围 | 样本数 | 结果 |
| --- | --- | --- |
| 合成帧进入长图控制器 | 100 | 首帧可用至显示、增长提交至刷新、关闭的最大耗时分别为 29.90、200.92、28.62 ms，均在预算内 |
| 面板清理 | 100 | 每轮窗口、图像计费和租约清零，流停止且识别队列空闲。关闭后 RSS 首末十轮中位数为 109.01、109.38 MiB，期间 35 次回落，开关采样峰值 111.14 MiB |
| 独立长图预览 | 30 | 首帧、追加、增长预览的 p95 分别为 0.81、10.00、0.98 ms |
| 2 Mpx 混排 OCR | 30 | 新建文档识别 p95 为 184.61 ms，取消界面最慢 2.13 ms，均在预算内。未复用应用识别结果，系统缓存状态未知 |

另在独立进程中对照 2 Mpx 同一图片，前 5 轮预热后统计 100 轮。以下均为测试宿主 RSS（MiB）。每轮关闭后窗口、图像计费、租约均清零，识别队列空闲。静置 3 秒时所跟踪的应用对象弱引用均清零。

| 路径 | 关闭后首十轮中位数 | 关闭后末十轮中位数 | 静置 3 秒 |
| --- | --- | --- | --- |
| 只开文档，不启用识别 | 148.89 | 111.06 | 111.03 |
| 识别完成，不展示选字界面 | 181.20 | 177.29 | 168.70 |
| 识别后在空白视图上挂载并清理系统选字视图 | 193.79 | 376.73 | 391.00 |
| 完整选字路径，首轮 | 215.77 | 384.74 | 399.34 |
| 完整选字路径，复验 | 210.91 | 299.12 | 283.89 |

单独挂载选字视图的 105 次均取得原生结果，且不经过编辑器选字绘制和焦点切换。完整路径复验后段有回落。高驻留现象可在挂载系统选字视图时复现，仅识别组没有出现同等增长。各路径渲染和等待时机不同，尚不能区分系统缓存、分配器驻留和未释放的内部对象，保留资源风险。

本轮只测单屏和指定样本。离散 RSS 不能确定在途缓冲峰值或 SDK 额外开销，本轮延迟结果也不能排除 2.9.9 的首次请求超时。最低系统、不同 DPI 设备与实际显示卡顿仍待测，P7-02 保持未勾选。

2026-12-29，[调整拼接后的长图复验](assets/acceptance/0.1.0-1-p7-inline/manifest.json)沿用相同预热和采样规则。100 次控制条开关后每轮窗口、图像计费和租约清零。关闭后首末十轮 RSS 中位数分别为 106.68、106.35 MiB。首帧显示、增长提交至刷新最大用时分别为 34.71、199.96 ms。独立预览 30 次，首帧、追加、增长预览 p95 分别为 0.80、9.85、0.94 ms。本次未重测 OCR 驻留。

2026-12-29，就地截图现用 Vision 路径单独补测。2 Mpx 固定样本、各组独立进程，5 次预热后取 100 次，关闭后首末十轮 RSS 中位数如下。每轮关闭后计费、租约和窗口归零，识别队列空闲。静置 3 秒后跟踪的弱引用清零。

| 路径 | 首十轮 MiB | 末十轮 MiB |
| --- | --- | --- |
| 就地编辑，不识别 | 142.27 | 129.59 |
| 就地编辑并识别 | 245.87 | 356.58 |
| 独立编辑窗口，原生选字 | 202.55 | 278.56 |

退出原生选字时主动关闭交互、用 CGContext 绘制就地选字底图的两组试验均未显示稳定改善，未保留实验改动。两种选字方式均观察到较高驻留，现有对照不足以定位内存持有方。P7-02 继续跟进。

2026-12-29，基于 `6eaea2f` 补测[识别内存与 Chrome 定向输入](assets/acceptance/0.1.0-1-p7-inline/manifest.json)。沿用同一张 2 Mpx 图、每组独立进程、预热 5 次再计 100 次。该轮实现与记录已随 `5e9d3e8` 提交并推送。下表为关闭后首十轮和末十轮的中位数，单位 MiB。物理占用读取 `TASK_VM_INFO.phys_footprint`，RSS 读取 `resident_size`。两项口径不同。

| 识别路径 | 物理占用首 → 末 | RSS 首 → 末 | 静置 3 秒物理占用 |
| --- | --- | --- | --- |
| 独立窗口，改动前 | 185.5 → 353.9 | 206.5 → 367.0 | 288.6 |
| 独立窗口，复用已清空的系统选字视图 | 174.9 → 173.5 | 203.0 → 201.5 | 94.6 |
| 独立窗口，复验 | 176.4 → 180.1 | 195.4 → 191.0 | 101.0 |
| 独立窗口，补测峰值 | 174.3 → 173.4 | 202.0 → 189.6 | 104.1 |
| 就地截图，完整选字 | 331.3 → 333.7 | 315.1 → 971.6 | 189.1 |
| 就地截图，增加可回收内存采样 | 303.1 → 331.4 | 301.6 → 467.5 | 180.7 |
| 就地截图，补测峰值 | 325.4 → 324.3 | 253.9 → 310.3 | 181.7 |
| 就地截图，仅识别 | 239.8 → 236.0 | 286.6 → 250.6 | 173.3 |

原生选字在连续开关时改善。跨窗口回归验证同时打开的文档各有自己的视图，旧控制器无法更改新选择，超过 2 秒不再复用。另用空图重复识别 100 次，修复前已关闭的持有者记录增加 100 条，改为精确归还输入租约后增量为零。此计数不能解释全部内存变化。

就地截图的 RSS 波动仍在。增加采样后，系统标记可回收的 `ledger_purgeable_volatile` 首末十轮中位数为 81.2 → 218.7 MiB。该组物理占用峰值 396.3 MiB。补测时独立窗口与就地截图的物理占用峰值分别为 198.5 和 389.3 MiB。此前 RSS 达 971.6 MiB 的一组没有采集此字段，不能用另一组数据推断其全部成因。以上样本每次结束窗口、图像计费、租约、识别队列均清零，静置后被跟踪的弱引用归零。P7-02 仍待验证。

2026-12-29，基于 `5e9d3e8` 继续验证就地 OCR。该轮优化已随 `ac40b87` 提交并推送。固定签名宿主、M4、单屏 2×，各组独立进程预热 5 次后统计 100 次。表内为关闭后离散采样，单位 MiB。最大采样不代表操作中的瞬时峰值。命令、日志指纹、静置读数及独立的物理占用峰值见[本轮证据的 inline_memory](assets/acceptance/0.1.0-1-p7-inline/manifest.json)。

| 输入与路径 | RSS p95 | RSS 最大采样 | 物理占用首十轮 → 末十轮中位数 | 可回收账目最大采样 |
| --- | ---: | ---: | ---: | ---: |
| 2 Mpx 完整选字，改动前 | 346.5 | 378.1 | 326.1 → 328.9 | 160.5 |
| 2 Mpx 完整选字，改动后 | 232.3 | 237.9 | 325.8 → 327.7 | 1.0 |
| 2 Mpx 完整选字，复测 | 241.7 | 243.7 | 325.0 → 329.2 | 1.0 |
| 2 Mpx 仅识别，改动前 | 367.7 | 424.4 | 234.7 → 225.6 | 244.5 |
| 2 Mpx 仅识别，改动后 | 231.8 | 231.9 | 198.8 → 187.7 | 1.0 |
| 小图，原放大复核 | 383.3 | 415.0 | 296.4 → 297.5 | 232.4 |
| 小图，缓冲复核 | 266.5 | 272.9 | 296.1 → 273.6 | 78.6 |
| 小图，最终复测 | 268.8 | 279.1 | 299.5 → 297.5 | 47.7 |

2 Mpx 仅识别组不挂载选字视图，也出现驻留波动。改动前两组 RSS 与 `ledger_purgeable_volatile` 的相关系数分别为 0.950 和 0.932。将分块直接绘入有预算的 BGRA 缓冲后，两组可回收账目最高降至约 1 MiB。完整选字的进程物理占用峰值为 376.3 → 374.6、375.9 MiB，变化较小。本轮没有重现历史末十轮 971.6 MiB 的 RSS，不能据此认定所有系统缓存或泄漏风险已排除。

1012×546 混排小图若首轮也换成 BGRA，原样例中两处 “and” 被识别成 “ana”。保留小图首轮 CGImage，仅在放大复核时改用显式缓冲。各组用自造五行样例逐次校验行数和英文短语，原有编号、中文、数字、跨行选区及坐标断言同时保留。小图仍有波动，保留跟踪。

2 Mpx 就地识别另测 30 次，预热后 p95 为 235.19 ms，取消界面响应 p95 为 1.08 ms、最慢 1.14 ms。应用没有复用识别结果，系统缓存状态未知。实验过程中一次直接调用识别适配器的英文用例耗时 13.69 秒，不计入预热样本。冷启动超时风险仍在。每组开关结束后窗口、图像计费和租约归零，队列空闲，静置 3 秒后跟踪的弱引用清零。

验证覆盖奇数宽度的跨块坐标、预算不足时保留源图、纯英文及混排复核。首次全量门禁与签名宿主重叠，测试进程连接前退出。分开执行后 Swift 包 102 项、应用宿主 100 项、签名 OCR 专项 25 项通过，保留 3 条既有探针警告。SDK 只编译。开发包已按固定签名备份、替换并恢复运行，正常启动三项权限预检通过。P7-02 保持未勾选，延期范围不变。

**2026-12-29 追加回溯 · 就地 OCR 的 971.6 MiB**

核对原日志 SHA-256 后重算，971.6 MiB 是关闭后末十轮 RSS 中位数，最大采样 1004.6 MiB，静置 3 秒仍为 956.5 MiB。首末十轮内部驻留从 225.8 增至 882.8 MiB，外部驻留约 87.7 MiB，物理占用中位数仅从 331.3 变到 333.7 MiB。内部驻留加压缩量的线性斜率约为每轮 7.56 MiB，接近 2000×1000 四通道图按 16 KiB 页对齐后的 7.64 MiB。原日志没有映射类型和可回收账目，无法逐页归因。

用同一签名宿主配置分别复测优化前后的生产代码。每组预热 5 轮、统计 100 轮，每十轮及静置后抽查本进程同尺寸 IOSurface。表中最大值均为离散采样，单位 MiB。完整数据见[验收清单中的 ocr_residency_forensics](assets/acceptance/0.1.0-1-p7-inline/manifest.json)。

| 2 Mpx 样例 | 关闭后 RSS 最大值 | 同尺寸映射驻留最大值 | 静置 3 秒 RSS |
| --- | ---: | ---: | ---: |
| 优化前，仅打开编辑器 | 169.45 | 0 | 119.14 |
| 优化前，仅识别 | 360.25 | 129.89 | 285.23 |
| 优化前，完整选字两组 | 644.72 / 320.88 | 382.03 / 61.12 | 205.45 / 210.20 |
| 优化后，仅识别 | 223.64 | 0 | 183.69 |
| 优化后，完整选字两组 | 240.16 / 244.23 | 0 / 0 | 193.27 / 209.72 |
| 优化后，用仓库内聚合采样复核 | 259.12 | 0 | 209.78 |

优化前首组完整选字在第 55 到 95 次关闭之间，同尺寸可回收映射从 10 增至 50 个，每十轮增加 10 个。对应驻留量从 76.41 增至 382.03 MiB，连续五个采样点均与系统可回收账目相符。第 105 次关闭后该账目自行降到 15.28 MiB，静置后降到 7.64 MiB。各组结束时窗口、图像计费、租约清零，队列空闲，静置后跟踪的弱引用清零。

独立探针分别使用 2000×1000、1600×960 图像。仅裁剪及创建 CGImage 识别处理器未观察到同尺寸映射。执行 Vision 识别时，12 次中分别有 11 次、12 次出现新的同尺寸映射，其中 10 次、12 次在自动释放池退出后仍标为可回收。显式 BGRA 输入未观察到同尺寸累积。独立探针延长至 105 轮时，BGRA 组的物理占用峰值反而较高（416.08 对 147.00 MiB），宿主完整选字各组则为 380.44–389.58 MiB。不能将 RSS 降低等同于物理占用同步降低。

证据支持旧版 Vision 识别期间产生的可回收图像缓冲是此次增长的主要候选原因。回放未达到历史数值，抽样会漏掉短时分配和不同步幅的缓冲。P7-02 仍未勾选，保留小图、其他设备及长期物理占用验证，原延期项不变。

**2026-12-29 追加验证 · 就地 OCR 的物理占用峰值**

基于 `38a9b03`，将相同的测试采样代码带入优化前的 `5e9d3e8` 独立副本。固定开发签名、M4、单屏 2×、2000×1000 样图。每组独立启动宿主，预热 5 次，统计 100 次。物理峰值取整个进程的系统高水位，包含启动和预热。其余读数在关窗后或静置 3 秒时取得，单位 MiB。见[证据中的 ocr_physical_peak](assets/acceptance/0.1.0-1-p7-inline/manifest.json)。

| 签名宿主 | 进程物理峰值 | 首次读到最终峰值的轮次 | 关闭后物理占用首末十轮中位数 | 静置后物理占用 | 关闭后 RSS 最大值 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 当前版，仅开编辑器 | 212.39 | 1 | 101.05 → 96.06 | 78.02 | 159.77 |
| 当前版，识别但不挂载选字视图 | 321.11 | 4 | 195.12 → 186.17 | 171.06 | 226.86 |
| 当前版，完整选字 | 388.74 | 9 | 324.26 → 319.34 | 176.64 | 242.58 |
| 优化前，完整选字 | 404.49 | 18 | 331.98 → 333.59 | 190.85 | 409.78 |

当前版完整选字从第 9 次到第 105 次关闭未再刷新峰值。每十轮及静置后的大块堆映射抽样为 26.95–26.97 MiB，分配器在用字节首末十轮中位数为 48.33 → 52.21 MiB。四组的图像计费、租约、窗口和识别队列在关闭后清零，静置后跟踪的弱引用归零。不同进程达到峰值的时刻不同，不能用两组峰值直接相减推算某个模块的开销。

另用独立副本跑 15 轮，每 10 ms 请求一次采样。完整选字的系统高水位为 376.06 MiB，最高采样 374.64 MiB 出现在发起识别至选字视图就绪之间。当时图形和神经网络账目分别为 108.12、66.94 MiB，静置后为 2.73、48.06 MiB。仅识别组的最高采样也包含 109.80 MiB 图形账目，无法将这部分全部归给选字视图。采样间隔最长 25.6 ms，未捕获全部瞬时峰值。

复核旧独立探针发现，延长循环时，样图的文字绘制次数也从 12 改成了 105，画布之外的文字会裁掉。每轮重绘并识别 40 次，12 次绘制的样图每轮得到 45 个识别结果，sRGB 和 DeviceRGB 下的物理峰值分别为 132.94、124.39 MiB。105 次绘制时每轮得到 50 个结果，物理峰值分别为 417.38、408.70 MiB。第 20 轮 sRGB 高峰组在绘入 BGRA 缓冲前后的堆在用量从 190.06 增至 199.04 MiB，执行识别后为 199.24 MiB。仅准备像素且从不执行识别的对照未复现同等物理峰值。

使用同一底图逐轮新建 RGBA 数据源时，独立探针将绘制换成逐像素交换红蓝通道，峰值从 416.42 降到 135.05 MiB。再用 105 次绘制得到的样图跑签名宿主，正式路径的峰值为 370.28 MiB，关窗后首末十轮物理占用中位数均为 328.03 MiB。直接换通道的实验副本峰值为 312.83 MiB，整组用时从 37.21 增至 41.07 秒。保留正式绘制、仅在测试副本每轮额外等待 25 ms，峰值同样降至 312.34 MiB，整组用时 40.13 秒。三组都是独立进程，不能把降幅单独归因于通道转换。两种实验改动均未进入产品。

本次 Swift 包 102 项和应用宿主 100 项通过，SDK 探针只编译，保留 3 条既有探针警告。独立 RGBA 格式试验异常退出，未纳入结果。临时密集采样首轮回调线程隔离有误，修正后重新跑完三组。开发包签名、名称、标识和二进制指纹未变，已从原路径恢复运行。P7-02 保持未勾选，继续保留不同设备、长期使用和原延期项待测。

**2026-12-29 追加优化 · 就地 OCR 分块直接转换**

上轮诊断已随 `21b5439` 提交并推送。本轮用 vImage 从已计费的编辑快照直接向目标分块写入 BGRA。没有增加等待或改用低精度识别。新旧版使用相同签名、同一 M4 和临时计时代码，各组独立进程。每组预热 5 轮后统计 100 轮，宽图统计 50 轮。进程物理峰值包含启动及预热，识别计时从进入 OCR 开始，至选字视图显示完成。所有对应轮次的文字、行框及光标位置摘要一致。见[证据中的 ocr_tile_conversion](assets/acceptance/0.1.0-1-p7-inline/manifest.json)。

| 完整选字样例 | 物理峰值 MiB，旧 → 新 | 耗时中位数 ms，旧 → 新 | 耗时 p95 ms，旧 → 新 |
| --- | ---: | ---: | ---: |
| 2000×1000 常规 | 319.33 → 320.39 | 226.05 → 225.10 | 230.35 → 229.24 |
| 2000×1000 常规复测 | 319.77 → 313.66 | 226.10 → 224.84 | 230.04 → 228.71 |
| 2000×1000 密集 | 314.80 → 315.61 | 289.76 → 255.04 | 325.30 → 272.31 |
| 3584×1024 宽图 | 352.72 → 341.00 | 231.43 → 227.63 | 280.24 → 240.30 |
| 3584×1024 宽图，反向复测 | 353.52 → 313.99 | 226.24 → 223.42 | 230.43 → 231.97 |

首轮宽图和部分 2 Mpx 测量期间另有编译。没有同时编译的宽图反向复测中，物理峰值降低 39.53 MiB，p95 增加 1.54 ms。2 Mpx 完整宿主的峰值有涨有跌，无法推定日常截图会固定节省多少内存。

为复核之前约 416 MiB 的独立探针高峰，另以同一回放程序链接两版生产模块，调用就地识别适配器，使用 2000×1000 密集样图。每进程预热 5 轮，统计 50 轮。先旧后新时物理峰值为 405.64 → 131.47 MiB，识别 p95 为 235.40 → 234.01 ms。先新后旧时按旧 → 新列出为 402.09 → 132.14 MiB、234.76 → 231.44 ms。后者首末轮堆在用量从旧版 35.98 → 306.73 MiB 变为新版 28.30 → 28.38 MiB。独立进程不含编辑器。首组旧版首次调用用时 14.24 秒，冷启动超时仍需跟踪。

工作区原签名基准完整选字 105 次，进程物理峰值 322.41 MiB，静置后 165.34 MiB。另跑 30 个预热后样本，识别 p95 为 230.11 ms，取消响应 p95 为 0.87 ms。新增测试覆盖偏移分块、不同源与目标行跨度、透明像素、边界拒绝及源数据保持不变。

Swift 包 104 项通过。完整宿主 98 项通过、2 项跳过，签名 OCR 专项 23 项通过、相同 2 项跳过。单独复跑原生窗口和就地三行拖选时仍未取得前台焦点。随后查询发现会话锁定，无法确定锁定起点，以上宿主数据不作为解锁桌面的交互验收。测试日志出现 MDB_MAP_FULL 与重复布局提示，质量检查保留 3 条既有探针警告。SDK 探针仅编译。开发包已按原身份备份、更新和恢复运行，正常启动权限预检均允许。P7-02 保持未勾选，前台拖选及原延期项待测。

<a id="p7-physical-wheel"></a>
#### 2.9.13 P5-06、P7-01 实体滚轮穿透与像素精度

2026-12-26，Chrome 159、单屏 2×、固定开发签名宿主。使用 2.9.11 的外部输入分支和独立 Chrome 测试页面。非激活控制条进入手动模式，兼容模式未勾选，测试没有合成输入。[构建、步骤、各次日志摘要与指纹](assets/acceptance/0.1.0-1-p7-physical/manifest.json)

- 首次由用户确认操作，Chrome 收到 6 次滚轮事件。测试页用 `Math.round(scrollY)` 报告 267 点，预期 1,752 px，实际 1,751 px。该次 XCTest 失败，旧读数已丢失小数，不能追溯为通过。
- 仅修正测试。保留页面小数位移，等读数稳定后用实际倍率换算，结果必须是整数且与图高严格相等。2× 独立对照首次失去窗口绑定，重开后页面自行移动 266.5 点，滚轮计数 0，增高 533 px，最终 1,751 px。此对照不计作实体滚轮。
- 快速滚动期间页面从 386 点跳至 1,341 点，累计 19 次滚轮事件。位移差超过 613 点的视口，触发 `ambiguousAlignment` 暂停，保留版本 8、图高 1,990 px。该轮未完成短距输出验证。
- 实体滚轮短距复验通过。Chrome 前台收到 1 次事件，移动 4 点，长图由 928×1,218 增至 928×1,226 px。自动驱动投递 0 次，结束后临时热键已释放。事件计数来自页面，不推断鼠标齿数。

结合 2.9.8 和 2.9.11 完成 P5-06。A06 仍保留默认定向滚动受限的结论，P5-02、P5-07 和 P7-01 未勾选。没有改变生产拼接规则、自动滚动默认设置或开发版签名身份。

<a id="p7-dual"></a>
#### 2.9.14 P7-01 双屏与真实桌面中断

2026-12-29，M1、macOS 27.2.1、Xcode 27.3，基于 `ac40b87` 构建 0.1.0（1）。本机首次登记开发签名，严格验签通过。用户先允许录屏，飞书手动实测后再允许辅助功能，开发包三项权限预检均为真。系统重开的是构建目录副本，可执行文件与固定开发路径副本的 SHA256 相同。102 项 Swift 包测试通过。[样例、指纹、步骤与观察](assets/acceptance/0.1.0-1-p7-dual/manifest.json)

- A01。两块独立 1920×1080、1× 屏，副屏在右。明确选屏得到左蓝右黄各自的冻结图。920×300 测试窗口分别以较大部分放在右屏和左屏，单独运行时两侧可见的绿色区域均正确吸附为 520×300 px。
- A01 异常。窗口大部分在右屏时，左屏冻结图在对应位置只显示蓝底，点击却选中 400×300 的几何交集。两组样例短暂重叠时，左侧可见的 520×300 区域也会因点击位置不同而选中不同宽度。旧样例退出后单独复验通过。初测只检查了窗口与屏幕的几何交集。未验证导出 PNG、混合 DPI 或副屏在左/上。
- A01 修复复验。冻结前对越出屏幕的窗口增加交集内的 AppKit 实际命中检查。原测试点 (1740,730) 命中蓝底，左屏不再误选 400×300，右屏点击 (145,730) 仍正确选中 520×300。合成回归覆盖不可见和仅部分采样点可见两种情况。最终版单独运行反向样例，左屏可见交集为 520×300，右屏只显示黄色底图且未误选 400×300。
- A02。用户确认悬停文字工具时提示出现，真实拼音候选窗能用 Esc 取消组词，重新确认“中文”后正常上图。
- A03、A05。右屏反向框选 800×300 的三行文字并贴图。工具模拟拖选未观察到高亮。用户在重建的贴图上用鼠标确认右屏可选，移到左屏后高亮保留且能重选。仅覆盖同倍率短图。
- A11。用户框选进入就地编辑后锁屏，17:02:09 收到 `screenLocked`，同秒可见窗口清空。用户确认解锁后无残留，17:02:26 同一进程重新进入截图，17:02:30 可见窗口再次清空。记录为一次外部行为通过，内部任务、流和监听释放仍需独立核对。
- A07、A08。本机查到 Lark 和 Claude 图形客户端。用户在飞书测试样例进入长截图，控制条显示已拼 3260 px 后暂停并提示往回滚一点。用户确认手动拼接内容连续，未允许辅助功能时未能触发自动滚动。未保存或读取聊天内容。Claude 图形客户端未测。
- 长图清晰度。用户反馈点完成后长图在编辑器中模糊。用自造文字和黑白竖线复验，宽度均为 1180 px。高度 722、2048 时画布底图与原图同尺寸，高度 3260、7600 时只剩 741×2048 和 318×2048。编辑器按原尺寸放大缩略图，细线已变灰。四组 PNG 解码后的 RGBA8 与输入逐字节相同。
- 清晰度复验。改为让画布使用含马赛克的原尺寸底图，矢量标注单独叠加。未裁剪且无马赛克时复用源图，不改变长截图控制条的缩略预览上限。新增 64×3260 黑白竖线测试在原代码上失败，修复后通过。以同样的四组样例复测，每张画布与输入等大，前 100 列黑白细线均无灰色采样，PNG 解码一致。修复版签名与指定要求核对通过，103 项 Swift 包测试通过。
- A07 自动滚动初测。重新启动固定路径的清晰度修复版，三项权限预检均为真。飞书在前台，确认正文可下滚，未开启 Chrome 兼容模式。1090×670 选区点自动开始或暂停后点自动继续，控制条均显示“向下滚动”，高度停在 670 px。500×650 选区自动开始后停在 650 px。该轮未定位自动回退原因。
- A07 手动与完成后画质。宽选区下滚时提示往回滚一点。窄选区同次会话手动滚动九次，每次追加 198 px，已拼 2432 px。目标变化暂停后点完成进入编辑器。原帧首屏抽样的 1527 个深色像素在对应位置均保留，269 对明暗采样点保持明显反差。下滚再回顶部复测一致。未核对全图接缝和历史加载。未保存飞书截图。
- A07 自动滚动修复。先让飞书的定向滚轮带上窗口编号和局部坐标。复验仍回退，发现两个同进程同边界的普通窗口，列表最前编号 185，实际九点均命中 164。增加飞书专用的重叠窗口核验，仍要求九点一致、前台和 AX 焦点正确，不能穿过其他应用或局部遮挡。自动回退时明确显示“已切换到手动”。
- A07 最终版。飞书个人助理 270×650 px 正文避开桌面工具浮层，未开 Chrome 兼容模式，未手动滚动。点自动开始后从 650 增至 1787 px，窗口命中校验失败时暂停在 3835 px。核对原窗口后点自动继续，已拼 4062、5654 px，主动暂停为 5882 px。点完成进入可滚动的长图编辑器。只确认该选区增长、暂停恢复和完成，未验证宽选区、历史加载及全部消息连续性。
- A04、A05 宿主复验。SDK 编译探针通过。生产检查未通过，100 项宿主测试中两项 OCR 用例失败。双色空白图首次超时，定向重测通过。中英混排将 `and` 识别为 `ana`、将“笺”识别为“箋”，用原提交独立构建复现相同两处错误。最终版 105 项包测试通过，101 项宿主测试仅此混排用例失败，保留原断言。
- A11。主屏编辑时拔插副屏，屏数从 2 降至 1 再回到 2。首次显示变化后原编辑窗消失，重连后同一进程可再次截图并退出，用户确认无残留。另一次尝试未确认切换到其他桌面，旧窗口短暂消失后再显示。仅重连时收到 `workspaceChanged`，不能据此认定独立 Space 切换通过。

<a id="acceptance"></a>
## 三、场景验收矩阵

结果列区分本次核验与历史证据。只有原始证据、实际版本和结果补齐后才标记通过。测试内容使用自造文本和图片，目标应用内不自动向他人发送消息。

| ID / 关联要求 | 环境与操作 | 预期与证据 | P7-01 结果 |
| --- | --- | --- | --- |
| A01 / R01 | 内屏 Retina、外屏非 Retina，显示器位于主屏左/上；全屏、反向拖框、窗口跨屏 | 每次只一屏，源像素尺寸与边界正确；录下坐标与导出尺寸 | [双屏 1×](#p7-dual)左右选屏正确，不可见区域误吸附修复后复验通过。混合倍率、左/上排列及导出尺寸待测。 |
| A02 / R02 R10 | 逐项检查共用工具栏/单色图标/选中与禁用/窄窗/VoiceOver 名称；图形设色/线宽、中文多行输入法及组合撤销重做 | 全入口可发现且模式/参数一致；导出与预览一致、一次手势一次撤销，输入法 Esc 正常；黄金图像及操作记录 | 部分通过。[工具栏和标注](#p3-07-evidence)、[边缘标注](#p7-wide-ocr)已测，[真实中文候选、Esc 与悬停](#p7-dual)通过，改版后多行组合撤销仍需复核。 |
| A03 / R03 | 多图置顶、拖动、10%/100%/800%缩放，跨屏移窗、裁剪后 Undo | 几何不漂移，原图不被裁掉，窗口均可关闭；内存回收观测 | 部分通过。宿主贴图与缩放回归通过，[同倍率移窗](#p7-dual)已由用户复验，跨 DPI 待测。 |
| A04 / R04 R05 | 中英/混排/多行文本，拖选跨 3 行，Cmd-C、再选、退出 OCR 后画箭头 | 只复制选区、无自动关闭、单 OCR 图标、I-beam、不出现放大镜；剪贴板对比 | 已有[前台选字](#p4-foreground)和[通用剪贴板](#p4-general)证据，[本机宿主复验](#p7-dual)的两处误识别见[逐行复核回归](#p7-mixed-review)。[超宽图跨列选字](#p7-wide-ocr)已复测。 |
| A05 / R04 | 长图 7,600/20,000 px、细字、空图、OCR 中裁剪/Undo/关窗 | 20,000 px 可见 tile 及缩放映射，连续拖选跨 3 个 viewport 不丢选区；空图可回编辑；晚到结果不复活；记录识别局限 | 已有[长图、混排和中断](#p4-05-evidence)证据，[短图同倍率跨屏](#p7-dual)通过，长图跨屏与混合倍率待测。 |
| A06 / R06 | Chrome 长页含视频/渐变/固定头尾，从顶部自动捕获、暂停 5 s 再恢复、到底 | 非激活条不抢焦点，手动滚轮穿透，按钮/临时热键暂停无新输入；idle 经独立帧验证与流失败分开，动态步长实测；预览、接缝和结束原因可核对 | 部分通过。[1×](#p5-07-live)与[2×](#p7-chrome-2x)手动回退可用。[Chrome 159 单屏 2× 默认自动通过](#p7-chrome-strict)，[兼容模式通过](#p7-chrome-compatibility)，[系统暂停热键与软件按行滚轮](#p7-chrome-input)及[实体滚轮穿透](#p7-physical-wheel)通过。 |
| A07 / R06 | 飞书聊天记录有重复消息/历史加载，分别自动与手动向下 | 不误报没有窗口；动态跳变保留结果且可恢复；无错行/重复/丢消息伪完整 | [飞书手动实测](#p7-dual)已拼至 3260 px，用户确认内容连续。修复版手动拼到 2432 px 并复验首屏清晰度。最终版自动拼至 5882 px，虚拟列表完整性待测。 |
| A08 / R06 | Claude macOS 图形客户端（登记 bundle ID/版本，不含终端 TUI）和不接受定向滚动的测试窗口 | 可用驱动实测，失败自动降级手动，不向其他 app 发事件 | 待测。本机已找到 Claude 图形客户端，未实测滚动。独立测试窗口证据见[驱动与回退](#p5-02-evidence)。 |
| A09 / R06 | 快速滚动无重叠、反向滚动、重复列表、全幅动画、目标关窗/移窗 | 不提交坏候选，不无限滚动，暂停原因明确，可输出已有部分 | 通过。[2× 实机](#p7-chrome-2x)补齐实际移窗并复核另 5 种异常。 |
| A10 / R07 | 长图右键复制并关闭；模拟剪贴板失败和导出期间再次编辑 | 成功关闭当前版本；失败或版本已变保留界面；不影响其他图和已有文件 | 通过。[长图输出及竞态](#p5-08-evidence) · [原生右键及命名剪贴板](#p7-native-menu)。 |
| A11 / R08 | 截图/贴图/菜单提示反复 100 次，移开鼠标、Esc、失焦、Space 切换、锁屏、拔屏 | 无尺寸标签/tooltip/放大镜孤窗；回调不重建窗口；日志与窗口清单无遗留 | 部分通过。[宿主 100 次](#p7-01-evidence)通过，[真实锁屏、拔插副屏](#p7-dual)后可再次截图。未成功切换独立 Space，拔除当前采集屏待测。 |
| A12 / R09 | 默认关闭重启；开启后标注/裁剪/缩放重启；主动关闭、设置缺失/损坏/未知 schema、current 丢失/损坏回退、轮换各步中断及 GC 并发 | 默认不恢复且不删除既有数据；开启还原当前状态但无 Undo 历史；清理必须匹配用户请求/generation；previous 回退、在途 blob 保护及未知 schema 不覆盖 | 通过。[签名开发版和故障注入](assets/p6-05-result.json)覆盖已提交状态恢复。 |
| A13 / 全部 | 拒绝/撤回录屏与辅助功能，热键冲突，磁盘满、内存/像素上限 | 不灰屏伪成功、不重启循环；已有图像保留、错误和恢复入口正确 | 部分通过。已测注入异常及预算上限，[权限入口与拒绝后引导](#p7-release-preview)用模拟状态验证，未更改系统授权。[系统暂停热键](#p7-chrome-input)已测合成按键投递、重复注册被拒和释放后重新注册。真实撤权待测。 |
| A14 / 全部 | Developer ID 版在新账户/另一台支持机器安装、授权、升级、回退 | 独立运行无需 Snipaste，签名版本可辨；授权和恢复兼容行为记录 | 待测。未发现可用 Developer ID Application 身份。无发行包、新账户或第二台机器验证证据。 |

纯逻辑测试重点为几何变换、历史原子性、拼接不修改拒绝帧、owner 独立租约/视图 token 配对、帧丢弃/取消回收、idle 与真超时分离、schema/删除授权校验；平台集成测试覆盖输出与窗口清理。黄金图比对允许明确的小范围字体抗锯齿差异，不放宽文字错位和接缝断行。性能与稳定性必须分开报告，功能通过不等于所有设备通过。

<a id="budgets"></a>
## 四、性能目标与量测方法

数值为首版工程预算，未实测承诺。基准设备先用本机 Apple Silicon，记录芯片、内存、系统和构建模式；最低 macOS 14.4 真机仍须独立验证。

| 操作 | 拟定可观察目标 | 测量边界 |
| --- | --- | --- |
| 首次静态截图进入编辑 | 权限已允许、显示器已枚举后 p95 ≤ 800 ms | 发起 capture 到可交互编辑，不把等待授权计入 |
| 普通标注拖动/缩放 | 4K 单图时主线程单帧 p95 ≤ 16.7 ms | 记录 Instruments 卡顿；后台渲染不可占满 MainActor |
| 长截图首帧/预览 | 首帧可用后 ≤ 300 ms 显示；增长提交后 ≤ 500 ms 刷新 | 区分采集与对齐；动态页面不能因稳定检测导致一直空白 |
| 内存 | 追踪 raster 不超过契约预算，100 次开关后无单调增长 | 同时报 RSS、追踪预算与 SDK 额外内存；不能以预算代替 RSS |
| OCR 与退出 | 2 Mpx 清晰文本目标 p95 ≤ 2 s；取消 UI ≤ 100 ms | 字体/语言/图像固定；晚到 SDK 工作只丢弃结果，不阻塞退出 |
| 清理 | 结束会话后 1 s 内会话窗口清零 | 菜单 tracking、模态面板、锁屏恢复也要观察 |

延迟类指标先预热 5 次，再至少采集 30 次独立操作，以排序后 ceil(0.95×N) 的样本计算 p95；OCR 缓存命中与未缓存分开记录。4K 画布交互至少测 3 轮、每轮 30 s，记录帧样本和卡顿；100 次清理回归后，session/document 的窗口及租约回到预期基线，RSS/SDK 缓存另列趋势，不能用它们掩盖追踪泄漏。

若不能达标，先记录实际数值和原因，评估降级或调整预算；不得悄悄缩小用户要求。长截图/OCR 的硬资源保护值统一在 [契约](../03-contracts/20261210-domain-contracts.md#limits)。

<a id="release"></a>
## 五、发布、成本与待决项

首次正式安装前确定最终 bundle ID、签名团队及源码/资源分发许可。它们不阻塞纯逻辑开发，但签名身份未冻结则不能反复覆盖正式 app。Developer ID 证书/公证服务是分发前置条件；账号凭据从本机 Keychain 或授权 CI 读取，禁止进库。发布包附版本号、构建号、提交与校验和；安装/更新后实际进程路径和签名必须核对。

同一应用的身份稳定不代替系统授权，也不保证跨电脑继承授权。升级先验证恢复 schema，支持相同 schema 的回退；出现新版未知 schema 保持原清单、不用旧版覆盖。旧 SnipasteEnhanced 不改动、不参与安装包，用户导出图片通过 PNG/JPEG 交换即可。

根据 P0 已验证的路径估算后续工程工时。区间含正常实现、集成、测试和文档维护，以单人顺序推进、可继续使用 Apple M4 开发环境并具备后续真机和客户端为前提。设备、账号、权限、公证服务等待另计；P1 工程和 P4/P5 真机数据出来后复核区间。

| 工作包 | 实现及集成估算 | 真机验证及交付估算 | 主要变量 |
| --- | --- | --- | --- |
| P1 工程与生命周期 | 6–10 小时 | 2–4 小时 | Xcode/SwiftPM 构建、窗口与任务清理 |
| P2 三种截图与文档输出 | 12–20 小时 | 4–8 小时 | 单屏几何、历史与输出事务 |
| P3 完整工具栏与贴图 | 20–34 小时 | 6–12 小时 | 各工具、输入法、共用 Canvas 与贴图回归 |
| P4 OCR 选字 | 13–23 小时 | 5–9 小时 | 分块边界、混排、文字选择和剪贴板 |
| P5 长截图 | 17–33 小时 | 7–15 小时 | 动态拼接、暂停恢复、三个目标客户端 |
| P6 可选恢复 | 10–17 小时 | 4–8 小时 | 文件事务、故障注入与恢复测试 |
| P7 全量回归与分发 | 5–9 小时 | 7–15 小时 | 最低系统、第二台机器、签名、公证和回退 |

| 待决/待验证 | 影响及是否阻塞 | 下一步 |
| --- | --- | --- |
| Apple Silicon/macOS 14.4+ 推荐基线是否覆盖其他电脑 | 不阻塞设计与本机开发；阻塞发布设备承诺 | 获取目标机器系统/架构并在 P0/P7 验证 |
| 飞书/Claude 图形客户端的定向滚动与虚拟列表 | 不阻塞 P1 至 P4 开发；阻塞对应兼容与发布结论 | P5-07 用客户端自造记录实测，保留手动/暂停边界 |
| 分块 OCR 的细字、混排和行内边界 | 阻塞 R04 产品验收 | P0 已验证长图连续选区的替代路径；P4 执行 A04/A05 全范围 |
| 最终名称、bundle ID、签名与分发许可 | 不阻塞当前设计；阻塞正式签名分发 | 首次发行前由用户确定身份和可用签名资源 |

<a id="results"></a>
## 六、设计基线的历史检查

| 检查 | 实际结果与范围 |
| --- | --- |
| SDK API type-check | 通过，exit 0；Xcode 27.2 / Swift 6.4.2 / host 27.2.1 / target arm64-macos14.4；[原始 JSON](../04-research/assets/sdk-probe-result.json) |
| 自有代码来源 | 记录旧仓库 commit 与四个候选文件 SHA256；未复制或修改旧代码；[指纹](../04-research/assets/reuse-manifest.json) |
| 文档结构/链接核验 | 通过；检查范围和数量以原始 JSON 为准；[原始 JSON](assets/document-check-result.json) 记录链接、锚点和检查范围，仅静态结构校验，不是应用测试 |
| 工程规范检查 | 通过，0 error / 0 warning；swift-format 6.4.4、SwiftLint 0.65.1；[原始 JSON](assets/quality-check-result.json) 明确 production_swift_files=0 |
| 质量门禁自检 | 本轮隔离回归通过，数量以绑定当前输入的原始 JSON 为准，含条件分支、init 参数、屏蔽登记、目录 schema、构建图、证据指纹和实现门禁；[原始 JSON](assets/quality-self-test-result.json)；不是 app 功能测试 |
| Claude 外部静态评审 | 首轮与引用补查完成；原六项 P1 在设计闭环；补充 P1/P2 已修订，最终原会话复核因额度上限未完成；[完整报告](20261210-claude-design-review.md) |
| 干净 Git 可见输入验证 | 仅复制 63 个 Git 可见文件、独立初始化临时 Git：质量通过，53 项自检通过，无工程时实现门禁按预期 exit 1；[原始结果](assets/clean-input-check.json) |
| 实际桌面与功能测试 | 本轮未执行；新应用尚未实现，A01—A14 全部待执行 |
| 图表预览 | 本轮无目标 Markdown 预览器渲染验证；Mermaid 已做文本边界检查，实际预览需后续核对 |

<a id="definition-of-done"></a>
## 七、验收完成定义与证据维护

### 7.1 三种“完成”分别记录

任务完成表示代码与针对性验证已交付；工作包完成表示该包所有任务及退出条件满足；完整发布完成还要求全功能、资源、兼容与分发证据齐全。不得因提交、编译成功、checkbox 已勾选或演示顺利直接跨级。

每个 P 编号任务只有同时满足以下条件才可勾选：

1. 该项约定的代码、实验、文档或发布产物已交付；涉及代码时进入对应职责位置，正常/失败/取消/晚到结果处理齐全，无空壳、恒真测试或关键 TODO。纯文档/决策项不为勾选而添加空代码。
2. 与产物相符的核验通过；代码项的相关纯逻辑/平台集成测试通过，UI/系统输入行为另有实际环境证据。四个模块测试和实际构建不代替交互结果，许可/文档项按各自证据验收。
3. 与现有范围、契约、目录和编码规范一致；公开行为变化同次更新权威文档，当前 diff 质量错误为零，警告有明确处理依据。
4. 留有实现 commit、适用 R/A 编号、验证命令/步骤及证据位置。勾选的证据若被后续变更影响，取消对应通过状态或重新验证，不能继续引用旧输入。

工作包退出还要求该工作包 checklist 的所有 P 任务已完成、对应 A 场景通过、失败/受限项已显式归因，且上一包的相关回归仍成立。用户已批准 P0-05 的两款客户端延期至 P5-07、P1-06 的真实锁屏回归延期至 P7-01，用户也同意 A01 双屏和 P3 剩余桌面回归待测并继续 P4。2026-12-22 用户批准 P5 剩余桌面回归随两款客户端延至 P7-01，继续 P6。延期项保持待测。P0 的关键结论在接入生产后须重新核验。共享契约的变更提交者负责同步受影响工作包。

### 7.2 需求到工作包与验收的追踪

| 需求 | 交付工作包 | 最终验收场景 |
| --- | --- | --- |
| R01 三种单屏截图 | P0、P1、P2 | A01、A13 |
| R02 完整共用工具栏 | P3，OCR/长截图可用性在 P4/P5 完成 | A02、A03、A04、A06、A10 |
| R03 贴图与裁剪/缩放 | P3 | A03、A10、A11 |
| R04 PDF 式跨行选字 | P0、P4 | A04、A05 |
| R05 单 OCR 图标/光标/无放大镜 | P4 | A04、A05、A11 |
| R06 自动/手动滚动截图 | P0、P5 | A06、A07、A08、A09 |
| R07 复制并关闭 | P2、P3、P5 | A10 |
| R08 浮层退出与稳定生命周期 | P1—P5 | A11、A13 |
| R09 恢复默认关闭且可配置 | P6 | A12、A13、A14 |
| R10 一致图标/基本参数 | P3—P5 | A02、A04、A06 |
| 支持环境、资源和独立分发 | P7，贯穿各工作包 | A01—A14 及第四节预算 |

### 7.3 完整产品的发布完成条件

以下条件全部满足才标“完整发布完成”：

1. R01—R10 均有当前版本的实现与验收落点，A01—A14 在声明的环境矩阵中通过；不能删去用户要求的工具、以全文 OCR 替代选字或只完成截图而漏掉贴图编辑。
2. Chrome/飞书聊天/Claude GUI 的自动、手动与回退结果分别可追溯；已知兼容限制与支持声明一致。主目标失败不能隐藏在一次自造页面成功后。
3. 无已知影响数据保留、错误系统输入、错拼、无出口窗口或进程循环的未解决缺陷；其他残余问题记录影响、可用回退、处理项及适用版本，不能把必需功能缺失改名为小问题。
4. 第四节性能目标和契约硬资源上限完成量测。未达性能目标时记录数据、原因与修订依据；硬资源保护、取消/清理和已有结果保留不可跳过。实际 RSS 与 SDK 占用单列。
5. 最低支持系统/架构、不同 DPI、干净账户与第二台支持机器有实际证据；签名、公证、权限、升级/回退和恢复文件保护通过。未测机器不纳入支持承诺。
6. 干净 checkout 能运行规定检查并生成与版本对应的产物，包内无 Snipaste/Qt/激活依赖或私有内容；版本、构建号、源码 commit、签名身份及 SHA256 可对应。
7. 文档、兼容说明和实际状态一致，使用者可找到打开主面板/设置、系统授权、退出、保存和已知限制的说明；原始验证材料可供维护者复查。

### 7.4 证据和 checklist 的维护方式

未来每个验收构建在 `docs/06-delivery/assets/acceptance/<build-id>/manifest.json` 维护自造素材的结果索引；未执行前不创建空结果目录或把示例当实测。原始日志可在已忽略的 `local-results/acceptance/`，入库记录写可复现命令、输入 hash 和必要脱敏摘要，不能只留下另一台电脑无法读取的绝对路径。用户聊天、私有截图、证书/凭据不入库。

| 每条验收记录必填 | 内容 |
| --- | --- |
| 标识与版本 | P 任务、R 要求、A 场景，源码 commit/工作树补丁摘要，app 版本/构建号及产物 SHA256 |
| 实际环境 | macOS/芯片/工具链，显示器位置/分辨率/缩放，目标客户端 bundle ID/版本，测试时权限状态 |
| 输入与步骤 | 自造样例名称与 hash、前置状态、实际执行步骤/命令、样本次数与预期 |
| 结果 | 通过/失败/受限/未执行之一，观察、输出尺寸/校验、错误码；性能写原始样本和统计口径 |
| 可追溯材料 | 可复现输入、日志/对照图索引，已知局限、关联修复及复验记录；保留失败事实 |

只有 `通过` 计入完成；受限/失败不作为同一路径通过，未执行保持待办。修复后新增复验记录并关联旧失败，不抹去发生过的问题。平台更新、目标客户端升级、捕获/拼接/坐标/存储契约变更后，重跑其影响到的 A 场景。

<a id="prepush-check"></a>
### 7.5 当前工程的生产检查

开发增量运行受影响模块测试、文档检查和生产检查。检查器或规则变化时另跑 `python3 scripts/check_quality.py --self-test`。SDK、工具链或平台适配接口变化时运行 SDK 编译探针。

```sh
python3 -B scripts/check_docs.py
env SDKROOT="$(xcrun --sdk macosx --show-sdk-path)" python3 -B scripts/check_quality.py --require-production
python3 -B scripts/run_sdk_probe.py
```

[生产检查](../../scripts/quality/build/production.py)依次执行 SwiftPM、Debug 测试构建、Release 构建和 Debug 宿主测试。两个构建均设置 `CODE_SIGNING_ALLOWED=NO`。运行前先保留未保存的工作，再从菜单退出同一开发标识的 Vistel。仅关闭主面板时进程仍可能持有[单实例锁](../../App/Vistel/Composition/VistelApp.swift)。若 Xcode 报告测试进程在连接前以 0 退出，先查同标识进程及其路径，勿直接重置权限或改签名。

<a id="p7-release-preview"></a>
**双配置构建检查**

[共享配置](../../App/Configuration/Base.xcconfig)的 `VISTEL_RELEASE_BUNDLE_ID` 默认为 `local.snaprill.screenpin.preview`，仅供本机 Release 验证。Debug 沿用 `local.snaprill.screenpin.development`。两组测试目标分别追加 `.tests`。日志、单实例锁与应用支持目录按实际应用标识区分，验证包不读取开发版的贴图和偏好。请勿将验证包替换到开发版安装位置。

检查有效标识、Hardened Runtime 和编译条件。仅 Debug 应用定义 `VISTEL_DEVELOPMENT`，另在入口校验开发标识。[产物检查](../../scripts/quality/build/release.py)读取生成的 Info.plist 和可执行文件，Debug 同时检查可选的调试动态库。要求 `--check-screen-recording` 与 `--check-scroll-access` 只出现在 Debug，Release 中不得残留开发标识。报告记录版本、构建号及主程序 SHA-256。正式发布前仍须确认发行标识和团队，更新配置与核验期望，并另行验证签名、运行时、公证和安装升级。该检查不会发布应用。

取得正式发行标识后，在独立构建中覆盖 `VISTEL_RELEASE_BUNDLE_ID`。对已签名并装订票据的应用运行 [check_release.py](../../scripts/check_release.py)，例如 `python3 scripts/check_release.py "/path/to/Vistel.app" --bundle-id "$BUNDLE_ID" --team-id "$TEAM_ID"`。核对应用标识、Developer ID Application 签名及团队、时间戳、Hardened Runtime、公证票据和 Gatekeeper 评估。脚本拒绝本地标识，不签名或提交应用。

2026-12-30，基于 `51d08c9` 的工作树，在 macOS 27.2.1、Apple Silicon、Xcode 27.3 上复核。新增检查首次检测到两个测试目标的标识互换，修正后应用和测试的四组配置均通过。测试代码首次编译时捕获可变授权状态导致并发诊断，改为主线程隔离的测试状态后编译通过。工程检查自测 56 项通过，SDK 探针仅编译。版本为 0.1.0（1），未签名的独立 Release 构建通过产物检查，主程序 SHA-256 前 12 位为 `13ee453d98b3`。未启动或安装 Release。

权限引导与设置窗口复用两项宿主用例各跑 3 轮，共 6 次通过。使用模拟状态确认打开面板不请求权限，显式点击才发起一次请求，拒绝后仍提供两个独立入口。核对跳转地址、跳转失败时的手动路径、返回刷新后禁用录屏请求，以及辅助功能可用但事件投递受限的提示。未实际打开系统设置、重置权限或模拟真实撤权。日志见本机 `local-results/release.eqGozsGP/` 的 `release.log`、`self.log`、`sdk.log` 和 `target.log`。

完整生产检查通过，SwiftPM 测试通过，Debug 和 Release 均构建并通过产物核对，Debug 宿主 114 项通过，失败和跳过均为 0，保留既有 7 条规范警告。见同目录 `gate.log` 和 `summary.json`。该次 Release 主程序 SHA-256 前 12 位为 `0ef16b747a38`，含 arm64、x86_64 架构，未在 Intel 设备上运行。独立构建的 Debug 包沿用原开发签名，已核对 Hardened Runtime。旧安装包和开发副本备份至同目录 `installed.previous` 和 `development.previous`，主程序指纹由 `8bfb98ec738a` 变为 `01464ab6b608`。新旧包严格验签通过，新开发版从 `/Applications/Snaprill.app` 启动，录屏、辅助功能和定向事件预检均通过。P7-03 至 P7-06 保持未完成。

**2026-12-30 评审剩余项复验**

在 `51d08c9` 加本地修改上使用 macOS 27.2.1、arm64、Xcode 27.3。证据在本机 `local-results/review-final.uDXK9rDx/`，与上一轮安装包分开记录。

- 用同步点暂停读取，关闭文档并以相同 UUID 恢复，再让旧任务返回。首次误收旧结果且保留租约（`reopen.log`），改为比较源图 LeaseID 后能取消旧读取并释放租约。常规包测试通过 146 项（`final-package.log`）。另选 9 项连续 5 轮通过，覆盖 10,000 份文档开关、编辑回执满额重试、同编号恢复、编码缓冲区增长、写入取消、清单轮换与在途读取、显示器 UUID 兼容、延迟绑定和滚动条边界（`concurrent-1.log` 至 `concurrent-5.log`）。
- 单独启用上文的 PNG 编码计时测试，7 次预览请求中位数 0.27 ms，最大值 3.02 ms（`final-latency.log`）。该结果仅覆盖请求到取得栅格的时间。
- 用本轮 Debug 库在后台执行合成图识别。五行中英混排识别与选区校验 10 次通过（`mixed.log`）。5000 px 宽图在就地和常规路径各测 5 次，每次均取得跨越 3584 px 分界的 6 行，检查中英行、重复词数量和选字位置数，未见跨块重复或截断。连续字母样例中的 `III` 在 10 次中均被识别为 `I|I`（中间为 ASCII 竖线），部分空格合并，仍有字符识别误差（`wide-1.log` 至 `wide-5.log`）。
- 工程自测初次发现空仓库样例沿用真实文件目录。改为先按样例生成清单，保留缺少实现时必须拦截的断言，59 项全部通过。SDK 探针仅编译。静态工程检查保留 7 条既有警告。Debug 测试构建、Release 本机预览构建及两组标识与诊断参数检查通过（`self.log`、`sdk.log`、`final-quality.log`、`build.log`、`release.log`、`identity.json`）。发行检查实际拒绝本机预览标识，团队不符、票据缺失和 Gatekeeper 结果用替身测试。未对正式签名包执行检查。
- 6 项窗口专项用例各执行 3 轮，18 次通过。覆盖设置写入期间勾选「不再提示」、贴图防抖与退出保存、Option 加滚轮平移、样式及热键读取、导出回执满额重试、模拟权限拒绝后的引导（`target.log`）。完整生产检查通过，包测试、Debug 与 Release 构建、宿主回归的退出码均为 0。Xcode 汇总 118 项通过，失败和跳过均为 0（`gate.log`、`summary.json`）。专项与全套有重叠。
- 开发包 0.1.0（1）沿用原签名身份，启用 Hardened Runtime。旧安装包和旧开发副本分别备份为 `installed.previous`、`development.previous`，主程序 SHA-256 前 12 位均为 `01464ab6b608`。新包安装至 `/Applications/Snaprill.app` 并启动，与开发副本指纹一致（`572e9756947c`）。新旧四份包均通过严格验签。录屏、辅助功能和定向事件预检均为允许，未修改系统权限。未安装 Release。本轮未覆盖真实撤权、独立 Space、客户端切窗、不同倍率和第二台设备。

<a id="p7-native-design"></a>
**2026-12-30 设计稿原生界面回归**

在 macOS 27.2.1、arm64、Xcode 27.3 上，使用设计稿提交 `d458153` 加本地实现。证据在本机 `local-results/design.uSi1VUVQ/`。主面板和关于窗口使用随稿插图，应用图标保持原样。应用资源中的 90 个图标与 `design/assets/icons.js` 对应路径一致，排除演示桌面的 Wi-Fi、电池和搜索。Lucide 许可与插图逐字节核对。菜单、提示和文件选择使用 AppKit 原生控件，演示桌面、示例文章不进入产品。

- 首轮专项 30 项中 29 项通过。主面板说明在四组紧凑尺寸下越界，修正后随完整回归重测。布局用例按交接清单的九组可见区域检查主面板子视图和浮栏按钮边界，并核对窄屏仍有复制和关闭入口。合成视图附件覆盖主面板、设置、浮栏、色板及长截图面板。预览附件使用模拟进度，未填充真实截图。九组尺寸未逐一做整屏像素比对。
- 宿主验证荧光笔、连续序号、撤销重做、序列化、命中与转为贴图。文字覆盖组词、多行提交、取消和边缘输入。长截图检查状态与像素尺寸、三按钮、暂停时 Esc 和选区避让。未对真实输入法、桌面客户端、跨屏和实体快捷键做本轮人工复验。
- 生产检查通过，保留 14 条非阻断规范警告，涉及复杂度与长度。工程自测 59 项通过，SDK 探针仅编译。常规包测试 146 项通过，可选 PNG 计时未启用。Debug、Release 构建与产物检查均通过。Xcode 汇总宿主 121 项通过，失败和跳过均为 0。专项与全套有重叠。见 `package.log`、`gate.log`、`summary.json`、`self.log`、`sdk.log`。
- 沿用开发签名和 Hardened Runtime。旧安装包及开发副本已备份为 `installed.previous` 和 `development.previous`，主程序 SHA-256 前 12 位为 `572e9756947c`。新安装包与开发副本均为 `652069b355ca`，四份严格验签通过。已从 `/Applications/Snaprill.app` 启动，录屏、辅助功能、定向事件预检均允许。未修改权限或安装 Release。

**2026-12-30 长截图预览高度调整**

根据验收反馈，在同一设计稿工作树上调整面板高度。证据位于本机 `local-results/scroll-height.j4mnAHco/`。工程静态检查及 Debug 测试构建通过。SwiftPM 常规测试 146 项通过，可选 PNG 计时未启用。独立开发包已按原身份签名并通过严格验签，主程序 SHA-256 前 12 位为 `932f24d23def`。

无窗口验证使用实际 ScrollPreviewView 和从面板提取的高度计算，直接向视图传入合成滚动事件。268×60 图像在 144 point 预览区上下各留 42 point，675×540 图像按宽 268 point 等比显示，高 214.4 point，面板计算高度为 305 point。图片增高至 720、950 和 1100 point 后面板保持 450 point。翻阅时追加内容保持顶部偏移，滚回底部后跟随新内容。详见 `offscreen.log`、`build.log`、`static.log` 和 `package.log`。

三项新增宿主测试及原有长截图面板回归共 13 项通过。随后把首次操作改为「开始」，与「暂停」「继续」统一图文排版。按钮状态、点击、预览和输出专项共 21 项通过，完整宿主 125 项通过，均无失败或跳过，专项有重叠。原安装版及开发副本 `652069b355ca` 已备份至 `local-results/scroll-actions.tdVfnTEY/`，实际安装并启动的按钮优化版为 `f8eab5878ad9`。三项权限预检通过，未修改快捷键和权限。

<a id="p7-codex-wheel"></a>
**2026-12-30 Codex 桌面端自动滚动**

用户指定的 Codex 桌面端标识为 `com.openai.codex`，版本 26.1218.102019。双屏同为 1920×1080、1×。在主屏当前对话正文用 675×540 px 选区实测，按钮优化版可进入自动状态，暂停和继续均有响应，但高度始终为 540 px，最后转为手动。该次面板读数在 `local-results/scroll-actions.tdVfnTEY/codexTrial3.log`。模拟功能键未能唤起选区，实测通过主面板「开始截图」拖框并按 S，不作为实体快捷键验收。

修正版针对该应用标识复用已验证窗口编号和窗口局部坐标的定向滚轮，保留前台与遮挡校验。使用同一对话的 675×540 px 选区复测，与上次水平位置略有不同，以避开正文边缘。高度从 540 增至 729、918 px，按暂停后两次读数均为 918，点击继续后增至 1107、1296，最终读到 2440 px。取消长截图后用 Esc 收起原选区，屏笺可见窗口数归零。未保存、复制或导出对话截图，未验证拼接图逐行内容或自动到底判定。

最终结果见本机 `local-results/codex-wheel.6sEsBVTH/` 的 `gate.log`、`summary.json`、`retest.log`。包测试、Debug 和 Release 构建通过，宿主 126 项通过，失败与跳过均为 0，剩余 14 条非阻断规范警告。已备份按钮优化版安装包及开发副本，主程序均为 `f8eab5878ad9`，修正版 `ab7118eb1741` 已从 `/Applications/Snaprill.app` 启动。新旧四份包严格验签通过。录屏、辅助功能和定向事件预检均允许。

<a id="p7-scroll-end"></a>
**2026-12-30 自动到底和 PNG 导出补测**

使用上述已安装开发版 `ab7118eb1741`（对应提交 `1c31fcd`）。本轮只验证自动停止及合成样例导出，不使用系统剪贴板。

- Codex 当前对话正文选区为 675×540 px。自动滚动后高度增至 1866 px，约 7.1 秒后自行进入编辑器，提示「可能已到底，请检查末尾」。按 Esc 退出，确认无残留窗口。未保存对话截图，未取得独立的滚动位置读数，只确认自动停止，无法判定最后一行是否完整。
- Chrome 独立临时配置加载本地合成页。两组样例均为 60 项、675×3240 px，逐像素行编码行号，选区为 675×649 px。变行高样例第 12 次滚动达到页面最大偏移 2591 px（3304 − 713），到第 17 次仍在底部。预览达到 3240 px，约 7.8 秒后自动进入编辑器。
- 通过编辑器保存变行高样例 PNG，解码后尺寸为 675×3240 px。逐行读出 1 至 3240，缺行、重复和错位均为 0，首尾完整。原图和导出图按 sRGB 比较，单通道最大差值为 2/255，像素值存在轻微差异。
- **修复前的等高列表提前暂停。** 每项 54 px 的重复布局连续两次在偏移从 227 增至 454 px 时暂停，已拼高度停在 876 px，提示「往回滚一点」。未误报到底，未完成全图导出。用源图按相同偏移离线回放，第二步正向 227 px 命中 59 行，反向 205 px 命中 56 行。次选命中数达到首选的 90%，触发 `VerticalAlignment` 的 `ambiguousAlignment` 保护。变行高样例同一步正常追加 227 px。

本机证据位于 `local-results/scroll-end.ou8gOHU7/`。Codex 见 `CodexBottom.log`、`Dismiss.log`，变行高样例见 `BottomPNG6.log`、`compare.log`，等高列表和离线回放见 `BottomPNG5.log`、`equal-retry.log`、`score.log`。

<a id="p7-equal-rows"></a>
**2026-12-30 等高列表误停修复与复测**

修复前按原图回放 12 次向下滚动，有 3 次无法对齐。重复分隔线会在错误位移得到较多命中，但编号与其他正文匹配率低。现先按精确匹配数、覆盖分区和内点比例筛选，再按命中数选取位移。接近阈值的竞争者仍可触发暂停，不依赖输入步长推断位移。判定规则见[长截图对齐](../02-domains/20261210-scroll-capture.md#alignment)。

新增引擎测试使用 60 个等高条目，选区为 128×649 px。旧版第 4 次提交返回 `ambiguousAlignment`。修复后逐步核对测量和提交结果，11 次推进 227 px，末步推进 94 px，最终 3240 行与源像素一致。回退 227 px 被拒绝，已拼内容不变。16 项拼接测试连续 5 轮通过，包含真正重复、跳跃和固定区域变化。用上次两张 675×3240 px 原图离线复核，每张均正确识别 12 次正向位移，反向共 24 次全部拒绝。

本机证据位于 `local-results/equal-list.zan8pjmZ/`，包括 `baseline.log`、`red3.log`、`stitch-1.log` 至 `stitch-5.log` 和 `replay.log`。完整生产检查见 `gate.log` 和 `summary.json`。147 项常规包测试通过，未启用可选 PNG 耗时测试。Debug、Release 构建通过，宿主 126 项全部通过，无跳过，保留 13 条非阻断规范警告。

旧安装包与开发副本分别备份到上述目录的 `installed.previous`、`development.previous`，主程序 SHA-256 前 12 位均为 `ab7118eb1741`。新版两份均为 `0f2db67f4c16`。四份包均通过严格验签，保留原开发签名身份和 Hardened Runtime。新版从 `/Applications/Snaprill.app` 启动，录屏、辅助功能、定向事件预检通过。见 `versions.log`、`permissions.log`。

安装后在独立 Chrome 临时配置中用同一组本地样例复测，选区均为 675×649 px。两组均在第 12 次滚动达到页面最大偏移 2591 px，此后至第 17 次保持到底。屏笺均自行进入编辑器，提示「可能已到底，请检查末尾」。未手动干预滚动。通过保存面板导出的两张 PNG 均为 675×3240 px，每张的行号均从 1 连续到 3240，缺失、重复和错位各 0 行。sRGB 单通道最大差值均为 2/255。

- 等高列表经过 876、1103 px 后继续增长，约 8.5 秒自动停止。首次保存文件名尚未确认，重新核对同一文件名与目录后完成导出。见 `equal3.log`、`save.log`、`equal3-compare.log`。
- 变行高对照样例约 8.3 秒自动停止。见 `variable.log`、`variable-compare.log`。两次均在保存后收起编辑器与控制条，关闭临时样例。

<a id="p7-image-viewport"></a>
**2026-12-30 长图与贴图查看改版**

长截图完成时以选区中心为参考，等比显示全图，边框与工具栏跟随图片。长图和紧凑贴图都关闭了滚动底色和滚动条。选择模式下拖动背景可移动，放大后超出可用空间的方向可拖动查看。缩放不改变输出像素。普通选区仍双击复制，长图和贴图双击无标注处切换全图与 100%。操作细节见[贴图与窗口交互](../02-domains/20261210-capture-edit-pin.md#pin)。

在屏笺测试宿主使用合成图与独立剪贴板。首次专项测试发现放大长图转贴图会扩大可见高度，导致末尾位置变化。限制转贴图时的初始大小后，编辑器与贴图 13 项专项全部通过。用 680×3240 px 图验证完整显示、水平移动、放大后拖到末尾以及转贴图前后的缩放和阅读位置。用 680×340 px 图验证缩小至原显示比例的 65% 后窗口与图像尺寸一致、指针位置稳定，复制得到原尺寸 PNG。另覆盖尺寸角标、裁剪、撤销和失焦保留文档。本轮未操作其他应用，未对实际聊天画面或第三方软件进行像素对照。

完整工程检查通过，SwiftPM 常规包测试、Debug 及 Release 构建成功。宿主 128 项全部通过，未跳过，保留 13 条非阻断规范警告。开发包沿用既有签名团队与 Hardened Runtime。已备份原安装包和开发副本（主程序 SHA-256 前 12 位均为 `0f2db67f4c16`），两处已更新为 `a0abb9040629`，四份包均通过严格验签。从 `/Applications/Snaprill.app` 启动后确认进程，录屏、辅助功能和定向事件预检均允许。

本机证据位于 `local-results/image-fit.vHAlVHL8/`，专项见 `transfer-before.log`、`targeted.log`，工程与宿主汇总见 `gate.log`、`summary.json`，安装见 `versions.log`、`permissions.log`，两份备份为 `installed.previous` 和 `development.previous`。

<a id="p7-pin-wheel"></a>
**2026-12-30 贴图滚轮快捷键**

在贴图上用 Control 加滚轮围绕指针缩放，Command 加滚轮连续调节当前窗口的不透明度，沿用 20% 至 100% 的范围。两种调整都按滚动量计算，短暂显示百分比。连续调整到两档之间时不勾选预设。见[贴图交互](../02-domains/20261210-capture-edit-pin.md#pin)。

本机证据位于 `local-results/pin-wheel.1JQMHoUl/`。用合成图和独立测试剪贴板执行 PinWindowTests 与 CropViewportTests，12 项通过。向宿主窗口直接分派按行和按像素的滚轮事件，核对小幅变化、反向调节、上下限、菜单勾选、另一张贴图不受影响、导出 PNG 保持原始透明度。普通鼠标滚轮缩放与 Option 加滚轮平移的回归通过。详见 `targeted.log`。未使用实体鼠标或触控板，未修改系统辅助功能设置。

首次全套宿主回归中，长图转贴图的查看位置断言失败，其余 128 项通过。向 213×506 point 的贴图重放同倍率显示属性通知后，窗口高度扩大到 989 point，纵向偏移从 506 变成 23。现在同倍率通知不再触发额外的缩放，实际显示倍率变化仍按新倍率重新映射。已将该通知加入长图转贴图测试，首次失败与复现见 `initial-summary.json`、`backing-red.log`。

修正后生产检查通过，包测试、Debug 与 Release 构建成功，宿主 129 项全部通过，无跳过，保留 13 条非阻断规范警告。证据见 `gate.log` 和 `summary.json`。已备份原安装包及开发副本（主程序 SHA-256 前 12 位均为 `a0abb9040629`）到上述目录的 `installed.previous`、`development.previous`，两处均更新为 `af69ca3bb8d6`。沿用原开发身份和 Hardened Runtime，新旧四份包均严格验签通过。已从 `/Applications/Snaprill.app` 启动，录屏、辅助功能与定向事件预检通过。见 `versions.log` 和 `permissions.log`。

<a id="p7-pin-grip"></a>
**2026-12-30 贴图悬停与手柄缩放**

移除新建贴图后强制显示操作栏的计时器。右上操作栏和右下手柄随鼠标移入、移出贴图一起显隐，拖动中保留，松手后根据指针位置更新。右下手柄以按下时的左上角为固定点，将指针位移投影到初始对角线上，复用画布视口，同步更新窗口和图片。见[贴图交互](../02-domains/20261210-capture-edit-pin.md#pin)。

本机证据位于 `local-results/pin-grip.6WvpnTWP/`。对 680×340 point 的窗口，模拟向右下连续移动 50 步，横向每步 1 point，纵向累计位移交替比横向多或少 0.5 point。按新旧公式计算，旧算法单步宽度变化范围为 −48 至 +52 point，新算法为 0 至 +2 point，见 `diagonal.txt`。

在屏笺宿主窗口用合成图、独立测试剪贴板和合成鼠标事件执行 15 项贴图及视口测试，全部通过。新增 3 项再各跑 4 次，均通过。核对移出后重新布局不露出控件、隐藏手柄不拦截点击、斜拖时宽度不回跳、左上角不漂移、视口不替换、拖回原点恢复尺寸，以及长图缩至 75% 后纵向偏移从 320 变为 240 point、窗外松手隐藏控件。详见 `targeted.log`、`repeat.log`。未使用实体鼠标或逐帧录屏评估视觉闪烁。

生产检查无错误，保留 13 条非阻断规范警告。包测试、Debug 和 Release 构建通过，132 项宿主测试全部通过，无跳过，见 `gate.log`、`summary.json`。旧安装包和开发副本已分别备份至上述目录的 `installed.previous` 和 `development.previous`。两处主程序 SHA-256 前 12 位均从 `af69ca3bb8d6` 更新为 `933b1c96f414`，新旧包均通过严格验签。已从 `/Applications/Snaprill.app` 启动，录屏、辅助功能和定向事件预检通过，见 `versions.log`、`permissions.log`。

<a id="p7-pin-square"></a>
**2026-12-30 贴图直角显示**

移除贴图内容层的 8 point 圆角和裁切，保留悬浮按钮样式。16 项贴图及视口专项通过。合成图在新建贴图、缩放至 65% 和长图转贴图后，内容层圆角半径均为 0。检查使用宿主窗口的图层属性，未对桌面截图做逐像素比对。

本机证据见 `local-results/pin-square.8wnwwZAb/` 下的 `targeted.log`、`gate.log` 和 `summary.json`。包测试与 Debug、Release 构建通过，132 项宿主测试全部通过，无跳过。保留 13 条既有规范警告。已备份安装包和开发副本，主程序 SHA-256 前 12 位从 `933b1c96f414` 更新为 `59f4c5c14c95`。新旧包均通过严格验签，已从 `/Applications/Snaprill.app` 启动新版，录屏、辅助功能和定向事件预检通过。见 `versions.log` 和 `permissions.log`。

<a id="p7-vistel"></a>
**2026-12-30 Vistel 工程与应用更名**

中英文共用 Vistel。应用入口、主面板、菜单、设置、权限说明、编辑和导出窗口及设计稿使用同一名称。Xcode 工程与 scheme 为 `Vistel`，目标为 `VistelApp` 和 `VistelAppTests`。SwiftPM 使用 `Packages/VistelKit`。开发诊断开关、可选测试变量和本地发行验证参数统一使用 `VISTEL_` 前缀。开发和预览标识保持不变，避免切换设置、恢复清单和单实例锁的命名空间。源码仓库已更新为 [lonny0622/vistel](https://github.com/lonny0622/vistel)。

[图标对照稿](../../design/Vistel/Flat/Comparison.png)展示框选、钉图、滚动、揭角、标注、取景六个方向。更名时这六个方案仅供评审，未写入应用图标。当时主面板和关于窗口沿用原图形，系统图标来自相同图形生成的十个 macOS 资源规格。

本机证据在 `local-results/vistel-brand/`。SDK 编译、59 项检查器自测、包测试、Debug 和 Release 构建均通过。两个配置的产物均核对显示名、包名、可执行文件名、图标声明和原有标识，保留 13 条既有规范警告。14 项菜单、窗口及 OCR 专项通过。首个英文识别样例耗时约 62 秒，期间采样显示 Vision 正在等待系统编译模型。中英混排用例通过。检查合成主面板和设置页，确认单行名称与窗口标题。完整宿主 132 项全部通过，无跳过。见 `self.log`、`sdk.log`、`targeted.log`、`gate.log`、`summary.json` 和 `synthetic/`。

原安装包和本地开发副本已分别备份至上述目录的 `installed.previous` 和 `development.previous`。新旧四份应用验签通过，主程序 SHA-256 前 12 位由 `59f4c5c14c95` 更新为 `0c34612d3dca`。从 `/Applications/Vistel.app` 启动新版后，录屏、辅助功能与定向事件预检通过。未重置权限，未使用个人贴图测试跨版本恢复。见 `versions.log` 和 `permissions.log`。

<a id="p7-vistel-icon"></a>
**2026-12-30 Vistel 浮贴图标及菜单栏**

应用图标采用 [B 浮贴原稿](../../design/Vistel/Glass/B-Float/macOS/Default.png)。工程内 AppIcon.icon 与原稿 Vistel.icon 的三个 SVG 和图层配置一致，主面板与关于页共用原稿 1024 像素默认渲染图。菜单栏使用 [18 点单色模板](../../design/assets/VistelStatus.svg)，以留白区分固定点、窗口和浮贴。截图命令继续使用取景框。

本机证据在 `local-results/vistel-b.dnw7YYAK/`。产物的 AppIcon.icns 和 Assets.car 均存在，资源目录包含浅色、深色和着色图层、菜单栏的 18 与 36 像素模板以及矢量资源。7 项专项通过，已核对主面板和关于页合成截图。状态栏预览用应用包中的模板离线渲染，未切换系统外观。

`gate.log` 和 `summary.json` 记录 SwiftPM、Debug、Release 构建及完整回归结果。133 项宿主测试通过，失败与跳过均为 0，保留 13 条既有规范警告。已将旧安装包与开发副本分别备份为 `installed.previous`、`development.previous`，四份应用均通过严格验签。主程序 SHA-256 前 12 位从 `0c34612d3dca` 更新为 `72f8be2e2a0e`。从 `/Applications/Vistel.app` 启动后，录屏、辅助功能与定向事件预检均通过。

**2026-12-30 清理重复应用入口**

本机在应用目录以外还收录了 61 份 Snaprill 与 9 份 Vistel，均为本项目构建或备份。逐文件核对 70 份 ZIP 后移除对应应用副本。以往记录中的应用备份路径为当时位置，现按原相对路径查询本机 `local-results/.vistel-cleanup.noindex/manifest.json`。清理后 Spotlight 和 LaunchServices 均只查到 `/Applications/Vistel.app`，运行进程未更换，严格验签通过。

<a id="p7-toolbar-hover"></a>
**2026-12-30 工具栏悬停提示**

[工具栏交互](../02-domains/20261210-capture-edit-pin.md#capture)改为在编辑视图内绘制气泡。主工具栏和参数栏共用延时与取消逻辑，保留菜单和辅助功能帮助。测试从窗口发送合成事件，检查实际气泡所在视图、名称、快捷键、避让方向和命中穿透，核对文字输入焦点不变。初测发现拖动手柄内的图标视图被当成独立控件，限定参数控件类型后，工具栏专项 9 项通过，无跳过。

本机证据目录为 `local-results/development.noindex/hover.smL3PHL4/`。首轮见 `targeted.log`，复测见 `retry.json`。已核对 `HintText.png`、`HintPalette.png`、`HintEdge.png` 和 `HintGrip.png` 四张宿主窗口渲染图。未采集桌面，未使用全局鼠标输入。实体多屏和系统中断场景仍按 A11 单独验收。

工程自测 59 项、SwiftPM、Debug 和 Release 构建均通过。完整宿主测试 137 项通过，失败和跳过均为 0。工程检查保留 13 条规范警告。见同目录的 `self.json`、`gate.log` 和 `summary.json`。旧安装包压缩为 `Vistel-1fb946f.zip`，解压后严格验签并逐文件比对通过。新版主程序 SHA-256 前 12 位为 `b69de92f52d0`。安装并启动后，录屏、辅助功能及定向事件预检通过。Spotlight 与应用注册查询仅返回 `/Applications/Vistel.app`。

2026-12-28 交互改版前在 macOS 27.3、Xcode 27.3、Swift 6.4.4 上复核。开发版运行时，首次宿主检查在连接前退出，未执行用例。确认仅有主面板后正常退出开发版，按原配置重跑通过。100 项 SwiftPM、79 项常规宿主测试通过，宿主跳过 0 项，SDK 编译探针通过。保留研究探针的 3 条既有长度警告。原路径开发版已恢复并验签。未重跑 Chrome 实体输入和 OCR 性能测试，这些结果见 2.9.11 至 2.9.13。

<a id="p7-scrcpy"></a>
**2026-12-31 scrcpy 投屏长截图**

第一版尝试定向滚轮。本机 scrcpy 5.0.1 进程为普通应用，无 Bundle ID。旧窗口目录要求非空标识，等待目标时收到滚轮也没有启动首帧采集。修复见[滚动目标与权限](../02-domains/20261210-scroll-capture.md#target)。合成窗口专项 24 项通过，包含等待时主动滚动启动、首帧可完成、等待指针时手动接管及拒绝其他前台进程。本机证据目录为 `local-results/development.noindex/scrcpy.0geVgTyi/`，见 `targeted.log`。

首轮完整回归的双灰度空白图 OCR 超时，后两项报告队列忙，见 `first-gate.json` 和 `first.json`。未修改 OCR 逻辑或超时。隔离复测 6 项通过，见 `ocr.log`。原配置完整重跑通过，工程自测 59 项、包测试 150 项、宿主 139 项通过，宿主跳过 0 项。Debug 和 Release 构建通过。13 条既有规范警告保留，本轮没有新增警告。见 `self.json`、`packages.log`、`gate.json` 和 `summary.json`。

旧开发包备份为 `Vistel-a612ffa.zip`，解压后严格验签及逐文件比较通过。安装并启动本机 1.0.0（构建号 2）开发包，主程序 SHA-256 前 12 位为 `7f15bd4c7e91`。签名身份与旧包一致，录屏、辅助功能及定向事件预检通过，见 `installed.sha256` 和 `permissions.log`。

用户在第一版实测自动和手动均无效，投屏页面需要鼠标拖动或手机触摸。第二版改为只观察画面，用户控制滑动。以下为第二版定向验证，本机记录位于 `local-results/development.noindex/mirror.4PHf7zAq/`。

- 关联包测试 76 项通过，含压缩噪声、等高行、反向和重叠恢复。合成窗口定向测试 24 项通过，模拟无滚轮输入时高度从 800 增至 926 像素，跳变后保留旧图并提示回滑，恢复后完成生成 1041 像素高的文档。见 `related.log`、`targeted.log`。工程检查无错误，14 条非阻断警告，其中 ScrollSession 长度新增 1 条，见 `check.json`。本次未跑全量回归。
- 同开发签名测试宿主仅按显式指定的 scrcpy 进程和窗口编号运行。首次因遮挡在采集前退出，见 `covered.log`。窗口可见后由用户滑动，两次均能在首帧完成，测试等高度增长超过 60 像素后点「完成」并读取生成的文档尺寸。第一次中途出现「已暂停」和「请往回滑」，恢复后从 293 × 472 增至 293 × 537 像素。第二次从 288 × 463 连续增至 288 × 527 像素。见 `resize.log`、`live.log`。未向手机发送输入，未保存投屏图片。实机未核对整页逐行连续性，也未分别验证两种滑动方式。
- 开发包 1.0.0（构建号 2）重新构建、严格验签并安装启动。上一版备份 `Vistel-scrcpy-7f15bd4c7e91.zip` 解压验签和逐文件比较通过。新主程序 SHA-256 前 12 位为 `d0530aa07f89`。录屏、辅助功能及定向事件预检通过。见 `development.log`、`installed.sha256`、`backup.sha256` 和 `permissions.log`。已发布的 v1.0.0 不含此修复。

<a id="update-log"></a>
## 八、更新记录

| 日期 | 变更摘要 | 关联模块 / 说明 |
| --- | --- | --- |
| 2026-12-31 | 记录 scrcpy 定向滚轮试验、画面拼接修复和实机成图尺寸 | R06 |
| 2026-12-30 | 登记工具栏悬停气泡、焦点和参数栏验证 | A02、A11 |
| 2026-12-30 | 记录重复应用清理和本地备份索引 | 本机构建 |
| 2026-12-30 | 记录 B 原稿、菜单栏模板及图标验证 | P7-03 |
| 2026-12-30 | 记录 Vistel 更名、应用图标资源与兼容范围 | P7-03 |
| 2026-12-30 | 核对普通贴图与长图转贴图的直角显示 | R02 |
| 2026-12-30 | 记录贴图悬停显隐与手柄缩放验证 | R02 |
| 2026-12-30 | 记录贴图不透明度与缩放快捷键的专项验证 | R02 |
| 2026-12-30 | 记录长图、贴图查看改版的转移位置修正、宿主验证和开发包更新 | R02、R06 |
| 2026-12-30 | 记录等高列表误停修复、像素比对和反向滚动保护 | R06、A06 |
| 2026-12-30 | 补充 Codex 自动停止、编号样例 PNG 校验及等高列表提前暂停复现 | R06、A06 |
| 2026-12-30 | 补充预览按钮三种状态、Codex 零位移复现及修正后自动滚动、暂停恢复与安装结果 | R06、A06 |
| 2026-12-30 | 补充长截图自适应预览的离屏验证与覆盖范围 | R06、A06 |
| 2026-12-30 | 登记设计稿接入、紧凑布局修正、宿主回归与开发副本备份 | R02、R03、R06、R10 |
| 2026-12-30 | 补充评审剩余项回归范围和独立发行包检查入口 | P7-01、P7-02、P7-03 |
| 2026-12-30 | 记录双配置检查、开发诊断隔离和权限入口验证范围 | P7-03、A13 |
| 2026-12-30 | 记录超宽图跨列选字与裁剪边缘标注回归 | P7-01、A02、A04 |
| 2026-12-30 | 记录跨文档预览延迟及资源回收专项 | P7-02 |
| 2026-12-30 | 补充失焦及贴图恢复回归范围和配额测试 | P7-01、A11、A12 |
| 2026-12-30 | 记录长截图停滞、启动重试及异步超时回归 | P7-01、R06 |
| 2026-12-30 | 追加混排小图复现和修复回归证据 | P7-01、A04 |
| 2026-12-29 | 加入快捷键、闪屏、退出和长图手动接管回归项 | P7-01a、P7-01c |
| 2026-12-29 | 补测双屏、选字、中文输入、锁屏、拔插及飞书，修复跨屏误吸附、飞书自动滚动和长图底图清晰度 | P7-01 · A01—A05、A07、A10、A11 |
| 2026-12-29 | 就地大图直接交换像素通道，核对峰值、识别时间和选字位置 | P7-02 · R04、A04、A05 |
| 2026-12-29 | 补充就地识别物理峰值、分配器统计和图像输入对照 | P7-02 · R04、A04、A05 |
| 2026-12-29 | 回溯 971.6 MiB 读数，补充签名宿主对照与 Vision 分阶段采样 | P7-02 · R04、A04、A05 |
| 2026-12-29 | 就地 OCR 像素缓冲、混排保护及驻留与取消耗时对照 | P7-02 · R04、A04、A05 |
| 2026-12-29 | 补测识别内存、原生选字隔离与 Chrome 定向投递及回退 | P7-01、P7-02 · R04、R06 |
| 2026-12-29 | 追加浮栏拖动、混排复核、重复列表拼接、整数角标、Chrome 切换与资源对照 | P7-01、P7-02 · R01—R08 |
| 2026-12-28 | 在原 P7-01 清单增加交互改版验收 | P7-01 · R01—R08 |
| 2026-12-28 | 同步当前兼容范围，补充单实例冲突排查和提交前复核结果 | R04、R06、P7 |
| 2026-12-26 | 复验实体滚轮穿透和快速滚动暂停，修正 2× 页面位移精度，完成 P5-06 | R06、A06、A09、P7-01 |
| 2026-12-26 | 补测系统暂停热键、在途滚动、按行输入、2× 性能和 OCR 选字视图内存，保留实体滚轮待测 | P5-06、P7-01、P7-02、A06、A13 |
| 2026-12-22 | 设置校验与恢复区保护 | P6-01 |
| 2026-12-22 | 贴图快照与原图校验 | P6-02 |
| 2026-12-22 | 恢复清单轮换与故障注入 | P6-03 |
| 2026-12-22 | 恢复开关、删除授权与设置界面 | P6-04 |
| 2026-12-22 | 签名包重启、坏图隔离与资源异常 | P6-05 |
| 2026-12-26 | 复验长图原生右键复制关闭，完成 P5-08 | A10 |
| 2026-12-26 | 补充 Chrome 兼容模式自动到底和控制条验证，核实 OCR 冷启动 | P7-01、A04、A06、A10 |
| 2026-12-26 | 分开验收 Chrome 自动滚动与手动回退，复核六项异常保护 | P7-01、A06、A09 |
| 2026-12-22 | 补录 Chrome 159 定向调用、独立验帧与零位移回退 | P7-01、A06 |
| 2026-12-22 | 登记远程结束后的 2× 长图复验和 A09 实际移窗 | P7-01 |
| 2026-12-22 | 核对干净副本开发签名与依赖，保留发行身份和许可待决项 | P7-03 |
| 2026-12-22 | 登记延迟与资源量测、长图首个状态修复、内存趋势和待测范围 | P7-02 |
| 2026-12-22 | P7-01 剩余桌面回归待测，暂缓正式发行证书，核对恢复区容量 | P7-02 |
| 2026-12-22 | 更新场景结果、100 次窗口回归和当前兼容限制 | P7-01 |
| 2026-12-22 | 登记 P5 剩余桌面回归待测，继续 P6 | P5、P6、P7-01 |
| 2026-12-22 | 补充授权后同一签名包的 Chrome 自动绑定与回退复测 | P5-07 |
| 2026-12-22 | 补充真实帧流、Chrome 六组样例、关窗保护与开发包更新后权限 | P5-03/06/07/08 |
| 2026-12-22 | 登记 Chrome 独立样例及常规门禁，区分可选桌面分支 | P5-07 |
| 2026-12-22 | 补充用户授权后同一开发包的三项预检结果 | P5-02/03/06 |
| 2026-12-22 | 记录含长截图控制条的签名开发包与两次系统权限预检 | P5-06 |
| 2026-12-22 | 验证拼接文档右键菜单动作、导出竞态及暂停后的部分结果 | P5-08 |
| 2026-12-22 | 补充控制条宿主回归及 P5-07 只读客户端核对 | P5-06 |
| 2026-12-22 | 登记时限、位移收敛、到底与手动回退验证 | P5-05 |
| 2026-12-22 | 补充拼接黄金图、拒绝帧、内存与边长边界证据 | P5-04 |
| 2026-12-22 | 登记帧缓冲、签名开发包实测及权限缺口 | P5-03 |
| 2026-12-22 | 登记长截图驱动与目标测试，系统投递待测 | P5-02 |
| 2026-12-22 | 长截图会话与部分结果验证 | P5-01 |
| 2026-12-22 | 复验短图及两种长图的系统剪贴板，实体跨屏仍待测 | P4-05 |
| 2026-12-21 | 新身份签名、独立包录屏预检及原生三行拖选复验 | P2 出口、P4-05 |
| 2026-12-21 | 核对新开发身份的团队差异和 P4 临时包名称，保留原包 | P2 出口、P4-05 |
| 2026-12-21 | 混排长图与识别中断回归 | P4-05 |
| 2026-12-21 | 单入口与编辑恢复 | P4-04 |
| 2026-12-21 | 跨视口选字与复制 | P4-03 |
| 2026-12-21 | 裁剪与识别坐标验证 | P4-02 |
| 2026-12-21 | 识别队列与超时复验 | P4-01 |
| 2026-12-21 | 将 P3 余下桌面回归列为待测，继续 P4，核实开发证书有效期 | P3-07、P4-01、P7-01 |
| 2026-12-21 | 组合标注、长图复制和清理回归 | P3-07 |
| 2026-12-21 | 工具栏入口与辅助功能验证 | P3-06 |
| 2026-12-21 | 贴图交接与独立窗口验证 | P3-05 |
| 2026-12-21 | 裁剪与视口验证 | P3-04 |
| 2026-12-21 | 记录画笔、中文输入组合和底图像素化复验 | P3-03 |
| 2026-12-21 | 补充图形交互、历史和裁剪后像素验证 | P3-02 |
| 2026-12-21 | 登记开发版签名与权限复核，双屏回归待测，继续 P3 | A01、A13、P7-01 |
| 2026-12-10 | 完成 P0-01 至 P0-04 实测与 P0-06 风险总结，登记 Chrome 回退及后续工时估算 | 飞书和 Claude GUI 延期至 P5-07；Claude 外部最终复核仍待续 |
