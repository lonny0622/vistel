# 换机开发交接说明

| 状态 | 对应源码范围 | 创建日期 | 最后更新 |
| --- | --- | --- | --- |
| 开发版换机交接，进度见实施清单 | App、Packages/VistelKit、docs、scripts、research、tools | 2026-12-10 | 2026-12-30 |

<a id="checkpoint"></a>
## 一、当前停在什么位置

原电脑交付的是设计基线。仓库现有独立应用、四个库及宿主测试，开发版处于回归验证阶段。新电脑先核对 Git 和环境，截图、滚动、打开权限页或桌面测试按用户对该电脑和任务范围的授权进行。

已提交设计基线 `c34916e`，开发计划和本交接说明也有独立提交。正式产品名为 Vistel，远端为 `git@github.com:lonny0622/vistel.git`。换机前核对本地 `main` 与远端的提交差异，当前工程和可用证据以实施清单为准。

已有技术选择、架构/契约、逐文件责任、编码和文档规则，以及质量检查器。接续时从[开发 checklist](20261210-implementation-validation.md#gates) 找到第一个未延期且具备执行条件的任务。任务、工作包和完整发布的完成条件见[验收完成定义](20261210-implementation-validation.md#definition-of-done)。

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

P0 的关键风险为非激活焦点和输入、idle 与到底证据、长图跨视口选择，以及目标客户端虚拟滚动兼容。各项研究结果和当前缺口见[实施与验证](20261210-implementation-validation.md#gates)。

<a id="transfer"></a>
## 三、通过 GitHub 迁移到另一台电脑

仓库为 [lonny0622/vistel](https://github.com/lonny0622/vistel)，本机 origin 已接入 `git@github.com:lonny0622/vistel.git`。不导出源码包。原电脑以普通 push 上传 main，不改写历史；新电脑在推送完成后克隆到尚未存在的目录：

```sh
git clone git@github.com:lonny0622/vistel.git ~/Developer/vistel
cd ~/Developer/vistel
git status --short
git log -3 --oneline
```

SSH 使用新电脑本人的正常 GitHub 配置，不从原电脑复制私钥；也可将 clone 地址换成 `https://github.com/lonny0622/vistel.git`，访问权限按该仓库实际设置处理。clone 成功后，检查 HEAD 是否与远端 main 一致，不只检查文件是否出现。

后续同步先核对 `git status --short` 与当前分支，再按实际状态 fetch/合并/推送；有分歧先比较提交，不强推或丢弃任一端内容。初始上传不代表发布了可安装应用，也不更改原 Claude 复核状态。

项目根目录可不同，代码和检查脚本按仓库相对路径定位。中英文产品名、工程与共享 scheme 均为 Vistel，应用目标为 VistelApp，本地包为 VistelKit。

Git 不携带被忽略的下载工具/编译缓存、私有数据、Snipaste/旧增强应用、激活信息、证书或系统权限。贴图恢复默认关闭，已启用时的清单和图片保存在本机应用数据目录，Git 克隆不会带走这些数据。开发版使用名称 Vistel，沿用标识 `local.snaprill.screenpin.development`，本机只保留 `/Applications/Vistel.app` 作为启动入口。临时构建和签名放在 `local-results/development.noindex/`，验签并安装后清理可执行副本。回退包用 `ditto -c -k --sequesterRsrc --keepParent` 压缩并核验，仅改后缀仍可能被系统作为应用收录。换机先核对签名身份和可用证书，系统授权以新电脑实际预检为准。见[开发身份及发行缺口](20261210-implementation-validation.md#p7-03-evidence)。

<a id="environment"></a>
## 四、新电脑的环境准备与只读预检

开发优先使用 Apple Silicon Mac；产品建议目标仍为 macOS 14.4+，实际支持须按 P0/P7 验证。产品部署目标与运行 Xcode 的系统要求不同，不保证任意 macOS 14.4 机器能运行本项目已验证的开发工具链。

| 已验证/固定项 | 新电脑处理 |
| --- | --- |
| 开发验证使用 Xcode 27.3、Swift 6.4.4，设计基线使用 27.2、6.4.2 | 先核对选中的完整 Xcode；新环境不同则记录差异并验证，不静默改全局 xcode-select 或提高产品最低版本 |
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

bootstrap 会联网下载固定 SwiftLint 到项目忽略目录，不改系统工具；后四项不安装工具，也不启动 Vistel 或发送桌面输入。SDK 探针只编译。初次预检省略 `--record`，保留旧环境历史证据；需要记录新环境时再使用它，并说明输入/环境变化。

开发验证时另行运行[生产检查](20261210-implementation-validation.md#prepush-check)。它会实际构建并启动测试宿主。先保存需要保留的工作，正常退出同一开发标识的 Vistel 实例。仅关闭主面板时菜单栏进程仍持有单实例锁。常规检查不启用 Chrome 输入、真实剪贴板或性能测试的可选分支。

<a id="review"></a>
## 五、外部评审与尚未闭环事项

Claude 首轮与修订复核已指出的问题都已修订；原六项 P1 的设计闭环由 R3 确认。R4 在读到构建检查器后因 Claude 会话额度中断，未给出最终结论。用户明确授权先提交当前基线，不等于取消问题追踪或取得 Claude 通过。

[评审元信息](assets/claude-review-metadata.json)保留原 native session ID、工作目录、输入指纹及错误事实。原会话与 Lima 登录/隔离配置在原电脑本机，**不包含在 Git 仓库**。新电脑不能仅凭一个 session ID 声称成功续接，也不要把原电脑绝对 VM 路径当成构建依赖。

需要再调用 Claude 时按[隔离评审流程](20261210-claude-review-workflow.md)配置本机环境并核对可访问范围。原会话能否恢复先实际确认；不能恢复时说明情况，由用户决定原电脑续接或新建独立评审，不能擅自更换模型、移植登录凭据或重复宣称上轮通过。当前交接不发起外部调用。

发布前还需最低支持系统/不同 DPI 实机、三目标客户端兼容、正式名称/bundle ID/签名与许可等证据，见[待决事项](20261210-implementation-validation.md#release)。这些不是本轮文档完成的阻塞，也不能被自动提升为已解决。

<a id="resume"></a>
## 六、恢复工作时可直接给接手 Agent 的指令

> 这是独立重写的 Vistel。先读 AGENTS.md 和 docs/06-delivery/20261210-developer-handoff.md，再读实施计划与源码/编码规范。换机先只读核对 Git 和环境，桌面测试按当前设备授权进行。按实施清单从第一个未延期且具备执行条件的任务继续，每个任务按完成定义留证据并更新原文。保留旧 SnipasteEnhanced。Claude 最终复核状态见评审交接。

按清单依赖推进可验证的增量。已明确延期的项目保留待测，补验前核对目标应用、设备和授权。不要继承旧 SnipasteEnhanced 的授权、进程或安装流程；新应用单进程，不注入闭源宿主，不反复重签正式副本。

<a id="update-log"></a>
## 七、更新记录

| 日期 | 变更摘要 | 关联模块 / 说明 |
| --- | --- | --- |
| 2026-12-30 | 说明唯一安装入口和回退包的归档方式 | 本机构建 |
| 2026-12-30 | 同步 Vistel 工程名、开发包路径和 Git 远端 | 工程与工作区 |
| 2026-12-28 | 更新开发阶段、工具链、恢复数据、签名及单实例测试前提 | 换机与生产检查 |
| 2026-12-10 | 登记原电脑设计交接和 GitHub 远端，整理换机预检、授权边界与恢复入口 | 开发状态以实施清单为准 |
