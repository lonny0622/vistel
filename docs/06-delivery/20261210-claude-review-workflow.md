# Claude 隔离评审接入与复用

| 状态 | 对应源码范围 | 创建日期 | 最后更新 |
| --- | --- | --- | --- |
| 接入已验证；支持原会话受控刷新复核 | 本机 claude-lima 包装器和 VM 导入网关 | 2026-12-10 | 2026-12-10 |

<a id="scope"></a>
## 一、接入范围与原理

用户已授权把 `/Volumes/campany/MyProject/ScreenPin` 加入 Claude 的持久项目登记。宿主入口为 `/Users/orvibo/.local/bin/claude-lima`，模型与语言沿用生效的 multi-model-dev 路由；本次为 review / claude-opus-5-5 / high，英文调用、中文交付。

导入时网关仅临时暴露 ScreenPin 的只读 bind；导入结束后移除宿主共享挂载，在 claude-dev 用户的 VM 内副本运行 Claude。宿主原目录不直接作为模型可写目录。其他项目规则和网络/用户隔离不变，没有新增整个用户目录的共享，也没有修改或重启 Lima 配置。

ScreenPin 已初始化独立 Git。导入器使用 tracked + untracked、排除 ignored 的路径集合，在 VM 建立合成输入基线；VM 提交不代表宿主提交。首次无 Git 的历史导入使用 VM 临时 Git 读取 .gitignore。local-results、private、.multi-model-dev、证书和其他忽略文件不应导入。嵌套仓库/子模块及指向项目外的链接需先单独核验，不凭目录共享自动授权。

<a id="start"></a>
## 二、每轮创建最新评审副本

在宿主终端执行，变量名只用于本轮工作区：

```sh
cd /Volumes/campany/MyProject/ScreenPin
export CLAUDE_LIMA_WORKSPACE="review-$(date +%Y%m%d-%H%M%S)"
/Users/orvibo/.local/bin/claude-lima workspace init
/Users/orvibo/.local/bin/claude-lima workspace status
/Users/orvibo/.local/bin/claude-lima workspace doctor
```

每次独立评审使用新工作区名，以导入当前文件。现有同名副本不会被自动刷新或覆盖；不能只重新调用 Claude 就假定已经读取宿主的新改动。工作区名限定为字母、数字、点、下划线和连字符，最多 64 字符。

实际评审由 multi-model-dev 保存任务包、文件指纹、工作区名和原生 session ID，使用 `--permission-mode plan`，不授权编辑、提交、安装或系统 UI。模型首先核对实际目录与文件，再读取设计和相关检查脚本；VM 不能执行 macOS SDK，不能把该限制误报为应用测试失败或改用其他电脑数据。

<a id="resume"></a>
## 三、会话续接与证据核对

继续同一轮评审时保留 CLAUDE_LIMA_WORKSPACE 和 Claude 原生 session ID，从项目宿主路径调用 `claude-lima --permission-mode plan --resume <原生ID>`。同一原生会话使用原 VM 工作目录；更换模型、范围或读写权限需按用户实际指令和技能规则处理。

若宿主材料已改变，先核对旧进程已结束及 VM 副本有无改动，再决定受控同步原副本或为新的独立评审创建新副本。当前命令不提供自动 refresh；不得覆盖一个正在工作或已有未收回改动的副本。宿主文件清单/hash 与 VM 导入清单/hash一致，且原始报告列明实际读取范围，才可将结果视作对应版本的评审。

受控刷新保持原 guest cwd 和原生 session ID：先确认旧进程退出、核对旧副本相对上次指纹无额外改动；用新 transport 工作区导入当前宿主 Git 可见文件并逐一对 hash；仅同步源文件到原副本，保留 .git 和会话位置，不带入忽略产物。删除也仅限旧输入清单中已从新清单消失的路径。记录新输入基线，更新 refs/claude-lima/input，使补丁导出不包含宿主提供的修订。最后复核同步后的 hash/状态，才恢复同一会话。原 HEAD 可保留原评审基线，因此当前 diff 有宿主修订是预期，不能把这些误报为 Agent 写入。此为管理端受控步骤，不是新增的 workspace refresh 命令；有未收回改动或进程仍运行时禁止覆盖。

CLI 的会话记录和报告在本机 multi-model-dev 配置同级 sessions 内，不放项目源码；项目中只维护归纳后的有效决定，不提交认证数据或模型会话日志。

<a id="maintenance"></a>
## 四、配置维护与回退

此机器的 host wrapper、guest importer 与 gateway 是配套规则；修改先备份并核对活动文件 SHA256。导入器以项目白名单控制源路径，网关以私有 mount namespace 和只读 bind 控制暴露，运行身份必须是非 root 的 claude-dev，禁止 agent forwarding。不能只改 host wrapper 后假定 VM 已接入，也不能让模型直接获得管理入口。

现有宿主规则源在 `/Volumes/campany/agent/codex/2026-11-18/wo/outputs/` 的 claude-lima、claude-lima-enter.sh 和 claude-lima-workspace.py。VM 活动目标分别为 `/usr/local/sbin/claude-lima-enter` 与 `/usr/local/libexec/claude-lima-workspace`。仅本机适用，迁移到另一电脑应重新配置，不把这些绝对路径作为应用构建依赖。

回退只撤销 ScreenPin 的登记及本次相应导入分支，按已保存备份核对；不停止其他任务、不重置 Claude 登录、不触碰宿主 ScreenPin 文件。旧的 VM 副本留待确认无用后清理。

<a id="update-log"></a>
## 五、更新记录

| 日期 | 变更摘要 | 关联模块 / 说明 |
| --- | --- | --- |
| 2026-12-10 | 登记 ScreenPin，并补充相同 cwd/session 的受控刷新、指纹和输入 ref 规则 | multi-model-dev；本机 Claude Lima 配置 |
