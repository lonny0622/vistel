# 换机开发交接说明

| 状态 | 对应源码范围 | 创建日期 | 最后更新 |
| --- | --- | --- | --- |
| 设计/计划已交接；本轮不启动开发或桌面测试 | Snaprill 独立 Git（技术工作名 ScreenPin）、docs、scripts、research、tools | 2026-12-10 | 2026-12-10 |

<a id="checkpoint"></a>
## 一、当前停在什么位置

用户要求在当前电脑完成文档和提交后停止，因为截图界面与测试输入会干扰日常工作；换电脑后再继续。读取或搬迁本项目不代表启动应用、触发截图/滚动、打开权限页或执行桌面测试的授权。本轮没有创建或启动新应用。

已提交设计基线 `c34916e`；后续开发计划和本交接说明作为另一笔本地提交保存，最新版本以 `git log -2 --oneline` 为准。正式产品名为 Snaprill（屏笺）；用户已创建并接入远端 `git@github.com:lonny0622/snaprill.git`。获取版本以该仓库的 main 为准。没有 `App/`、`Packages/` 生产工程或可安装产品；不能把源码仓库当应用安装包。

已有技术选择、架构/契约、逐文件责任、编码和文档规则，以及质量检查器。P0—P7 的 48 个开发任务尚未开始，唯一进度权威为[开发 checklist](20261210-implementation-validation.md#gates)；任务/工作包/完整发布的完成条件在[验收完成定义](20261210-implementation-validation.md#definition-of-done)。

上一电脑完成过 53 项检查器回归、文档/质量检查、SDK type-check 和干净 Git 可见输入副本验证。原始 JSON 见[实施检查结果](20261210-implementation-validation.md#results)，仅证明其记录的环境与输入；不是新应用功能验收，也不是新电脑已经通过。

<a id="reading"></a>
## 二、接手时的阅读顺序

| 顺序 | 权威入口 | 接手要掌握的内容 |
| --- | --- | --- |
| 1 | [AGENTS](../../AGENTS.md)、[根 README](../../README.md) | 当前授权边界、固定入口和检查命令 |
| 2 | [实施计划](20261210-implementation-validation.md#gates) | 依赖、P0—P7 checklist、退出条件和待续评审 |
| 3 | [功能范围](../00-product/20261210-scope.md#requirements) | R01—R10；完整基础工具栏、单屏、恢复默认关闭 |
| 4 | [系统架构](../01-architecture/20261210-system-design.md)、[源码组织](../01-architecture/20261210-source-layout.md) | 五模块边界、owner/窗口、目录与每个文件的职责 |
| 5 | [契约](../03-contracts/20261210-domain-contracts.md)、[编码规范](../05-governance/20261210-coding-standards.md) | 状态、lease/视图 token、并发/取消、预算、命名/规模与窄例外 |
| 6 | [领域索引](../README.md)、[文档维护](../05-governance/20261210-documentation-policy.md) | 捕获/编辑/贴图、OCR、滚动机制及同次更新规则 |
| 7 | [评审交接](20261210-claude-design-review.md#final-recheck) | Claude 已闭环部分、后续修订和最终复核未完成事实 |

下一步是 P0 平台风险实验，不是直接铺满所有模块或批量制作图标。关键风险为非激活焦点/输入、idle 与到底证据、长图 Live Text 跨视口选择，以及目标客户端虚拟滚动兼容。

<a id="transfer"></a>
## 三、通过 GitHub 迁移到另一台电脑

仓库为 [lonny0622/snaprill](https://github.com/lonny0622/snaprill)，本机 origin 已接入 `git@github.com:lonny0622/snaprill.git`。不导出源码包。原电脑以普通 push 上传 main，不改写历史；新电脑在推送完成后克隆到尚未存在的目录：

```sh
git clone git@github.com:lonny0622/snaprill.git ~/Developer/snaprill
cd ~/Developer/snaprill
git status --short
git log -3 --oneline
```

SSH 使用新电脑本人的正常 GitHub 配置，不从原电脑复制私钥；也可将 clone 地址换成 `https://github.com/lonny0622/snaprill.git`，访问权限按该仓库实际设置处理。clone 成功后，检查 HEAD 是否与远端 main 一致，不只检查文件是否出现。

后续同步先核对 `git status --short` 与当前分支，再按实际状态 fetch/合并/推送；有分歧先比较提交，不强推或丢弃任一端内容。初始上传不代表发布了可安装应用，也不更改原 Claude 复核状态。

项目根目录可不同，代码和检查脚本按自身相对路径定位；原机器 `/Volumes/campany/MyProject/ScreenPin` 仅为本机位置。Snaprill 是产品/仓库名，ScreenPin 是当前设计的技术工作名；模块/类型名的后续调整须同步目录清单和调用约束，不能部分替换。

Git 不携带被忽略的下载工具/编译缓存、私有数据、Snipaste/旧增强应用、激活信息、证书或系统权限。新电脑按下一节准备本机工具；没有新应用，因此没有需要迁移的 Snaprill 用户恢复数据。

<a id="environment"></a>
## 四、新电脑的环境准备与只读预检

开发优先使用 Apple Silicon Mac；产品建议目标仍为 macOS 14.4+，实际支持须按 P0/P7 验证。产品部署目标与运行 Xcode 的系统要求不同，不保证任意 macOS 14.4 机器能运行本项目已验证的开发工具链。

| 已验证/固定项 | 新电脑处理 |
| --- | --- |
| Xcode 27.2、Swift compiler 6.4.2 | 先核对选中的完整 Xcode；新环境不同则记录差异并验证，不静默改全局 xcode-select 或提高产品最低版本 |
| swift-format 6.4.4 | policy.json 固定，必须匹配；不是随意安装一个新版替代 |
| SwiftLint 0.65.1 | 缓存不随 Git 搬迁，使用 bootstrap_quality.py 下载指定资产并核对固定 SHA256 |
| Python 3.9+、Git | 用 python3/Git 执行项目脚本，记录实际版本；无需 Node/Qt/Ghidra/Snipaste SDK |
| SwiftParser/SwiftSyntax | 来自选中 Xcode 自带 host modules，helper 在本机重编，不复制另一台电脑的 helper 二进制 |

先检查环境，不启动产品：

```sh
xcodebuild -version
xcrun swift --version
xcrun swift-format --version
python3 --version
git --version
```

Xcode 的首次安装/许可准备由新电脑使用者完成。工具不齐或版本不符时先报告，不修改阈值伪造通过。准备好工具后可显式运行：

```sh
python3 scripts/bootstrap_quality.py
python3 scripts/check_docs.py
python3 scripts/check_quality.py
python3 scripts/check_quality.py --self-test
python3 scripts/run_sdk_probe.py
```

bootstrap 会联网下载固定 SwiftLint 到项目忽略目录，不改系统工具；后四项不安装工具，也不启动 ScreenPin 或发送桌面输入。SDK 探针只编译。初次预检省略 `--record`，保留旧环境历史证据；需要记录新环境时再使用它，并说明输入/环境变化。

当前执行 `--require-production` 应因产品工程缺失失败，不能作为预检故障去补空壳。P1 工程建立后它会真正构建并运行测试；涉及 UI 的测试需在用户明确开始且不影响工作时再执行。当前没有构建/启动 app 的快捷命令，不编造 `open` 或安装步骤。

<a id="review"></a>
## 五、外部评审与尚未闭环事项

Claude 首轮与修订复核已指出的问题都已修订；原六项 P1 的设计闭环由 R3 确认。R4 在读到构建检查器后因 Claude 会话额度中断，未给出最终结论。用户明确授权先提交当前基线，不等于取消问题追踪或取得 Claude 通过。

[评审元信息](assets/claude-review-metadata.json)保留原 native session ID、工作目录、输入指纹及错误事实。原会话与 Lima 登录/隔离配置在原电脑本机，**不包含在 Git 仓库**。新电脑不能仅凭一个 session ID 声称成功续接，也不要把原电脑绝对 VM 路径当成构建依赖。

需要再调用 Claude 时按[隔离评审流程](20261210-claude-review-workflow.md)配置本机环境并核对可访问范围。原会话能否恢复先实际确认；不能恢复时说明情况，由用户决定原电脑续接或新建独立评审，不能擅自更换模型、移植登录凭据或重复宣称上轮通过。当前交接不发起外部调用。

发布前还需最低支持系统/不同 DPI 实机、三目标客户端兼容、正式名称/bundle ID/签名与许可等证据，见[待决事项](20261210-implementation-validation.md#release)。这些不是本轮文档完成的阻塞，也不能被自动提升为已解决。

<a id="resume"></a>
## 六、恢复工作时可直接给接手 Agent 的指令

> 这是独立重写的 Snaprill（技术工作名 ScreenPin）。先读 AGENTS.md 和 docs/06-delivery/20261210-developer-handoff.md，再读实施计划与源码/编码规范。设计和计划已提交，P0—P7 尚未开始，Claude 最终复核仍未完成。本轮先只读核对 Git/环境并汇报，不运行截图、滚动、权限页面或桌面测试，不改动旧 SnipasteEnhanced。等我明确说开始 P0 后再按 checklist 推进；每个任务按完成定义留证据并更新原文，不另建重复计划。

开始实施后一次推进一个可验证增量：先 P0 风险证据，随后 P1 真工程/窗口生命周期，再按依赖推进。不要继承旧 SnipasteEnhanced 的授权、进程或安装流程；新应用单进程，不注入闭源宿主，不反复重签正式副本。

<a id="update-log"></a>
## 七、更新记录

| 日期 | 变更摘要 | 关联模块 / 说明 |
| --- | --- | --- |
| 2026-12-10 | 按用户要求停在文档/提交阶段，落实 Snaprill 产品名和真实 GitHub 远端，整理克隆/环境预检、评审续接边界与恢复入口 | ScreenPin；开发计划和验收证据权威保持原位 |
