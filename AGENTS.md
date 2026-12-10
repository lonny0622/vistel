# ScreenPin 工程指南

## 一、阅读入口

先读 [README](README.md)、[文档索引](docs/README.md) 、[源码目录与文件职责](docs/01-architecture/20261210-source-layout.md)、[编码规范](docs/05-governance/20261210-coding-standards.md) 和 [文档维护制度](docs/05-governance/20261210-documentation-policy.md)。本指南是固定工具入口；制度正文仅维护在文档维护制度中。

## 二、工作边界

当前交付为独立应用设计及开发计划，生产实现、安装替换、权限重置、签名变更与对用户电脑发送测试输入不属于本轮交付。用户明确要求本机完成文档后提交即停止，换机按 [开发交接](docs/06-delivery/20261210-developer-handoff.md)继续；本轮不启动应用或桌面测试。后续用户授权实现时，按实施顺序推进，不因设计流程反复请求已获授权。

新项目不得链接 Snipaste、QtBridge、Launcher 或其激活数据。旧项目只作为可追溯的自有算法候选来源；复制前审查耦合、来源与许可，保留文件指纹和适配测试。禁止将聊天截图、证书、凭据、授权文件和应用二进制提交到仓库。

## 三、变更核验

开发任务、阶段退出条件与验收证据统一维护在 [实施与验证](docs/06-delivery/20261210-implementation-validation.md#gates)，只有符合其完成定义才勾选；不另建重复进度表。设计变更提交者同步维护对应主题和必要索引。文档运行 `python3 scripts/check_docs.py`；结构和 Swift 规范运行 `python3 scripts/check_quality.py`（P1 起加 `--require-production`）；SDK 探针运行 `python3 scripts/run_sdk_probe.py`。实现后测试入口按实施文档建立，未执行的验证必须标为计划。不得把编译通过或旧应用测试结果写成新应用验收通过。新增 Swift 文件先登记 config/quality/layout.json 的职责，不创建 Common/Utils 或全局 Models/Services；阈值与命名以编码规范和 policy.json 为准。

调用 Claude 外部评审前阅读 [隔离评审流程](docs/06-delivery/20261210-claude-review-workflow.md)，每轮独立评审使用新的 CLAUDE_LIMA_WORKSPACE 并核对输入指纹；同名 VM 副本不会自动刷新，续接原会话须记录原工作目录和材料版本。

提交、推送或历史改写按用户当前授权执行；已明确要求修订、复核后提交时，在条件满足后直接本地提交，不重复请求确认。旧项目授权不自动扩展为新项目授权。不使用会影响旧项目或已安装应用的清理命令。
