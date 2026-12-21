# Snaprill 文档索引

本项目于 2026-12-10 新建。以下为设计与当前实现入口。交付状态以实施与验证的证据为准。日期表示主题创建日，后续在原主题修订。

## 一、按任务阅读

| 要解决的问题 | 权威主题 | 当前状态 |
| --- | --- | --- |
| 做哪些功能、什么算完成 | [范围与验收要求](00-product/20261210-scope.md) | 用户范围已确认；技术边界列为建议 |
| 为什么选原生 macOS、复用哪些代码 | [技术选型研究](04-research/20261210-platform-selection.md) | 建议已形成；含本地编译证据 |
| 模块怎样协作、窗口由谁清理 | [系统架构](01-architecture/20261210-system-design.md) | 设计稿 |
| 截图、完整工具栏、裁剪与贴图怎样工作 | [截图、编辑与贴图](02-domains/20261210-capture-edit-pin.md) | 已接入，部分桌面场景待测 |
| 动态页面、飞书聊天如何滚动拼接 | [长截图机制](02-domains/20261210-scroll-capture.md) | 已接入会话、拼接和控制条，客户端待实测 |
| 跨行选字、复制并保留界面 | [OCR 选字](02-domains/20261210-text-selection.md) | 单屏选字与复制已验证，实体跨屏待测 |
| 类型、方法、错误与存储字段 | [跨模块契约](03-contracts/20261210-domain-contracts.md) | 设计权威；实现时交接至类型定义 |
| 每个模块、目录和文件负责什么 | [源码组织与分层](01-architecture/20261210-source-layout.md) | 后续实现采用；含生成的文件清单 |
| 命名、抽象、函数规模及格式怎样约束 | [Swift 编码规范](05-governance/20261210-coding-standards.md) | 本项目采用；检查工具可执行 |
| 怎样写、更新、合并文档 | [维护制度](05-governance/20261210-documentation-policy.md) | 本项目采用 |
| 本次设计有哪些外部评审发现 | [Claude 设计评审](06-delivery/20261210-claude-design-review.md) | P1/P2 已修订；Claude 额度受阻，最终复核待续 |
| 编码过程中怎样持续请 Claude 评审 | [Claude 隔离评审流程](06-delivery/20261210-claude-review-workflow.md) | 本机已登记；独立评审新副本，续接受控刷新原副本 |
| 开发计划、checklist、验收完成条件和待决项 | [实施与验证](06-delivery/20261210-implementation-validation.md) | 实现与验收以原 checklist 为准 |
| 换电脑如何带走项目、准备环境和恢复工作 | [开发交接](06-delivery/20261210-developer-handoff.md) | 设计基线交接资料，续接时先核对当前实施记录 |

## 二、来源与使用

本轮为新建项目，不迁移旧项目正文。旧工程仅作研究材料，定位见选型研究。各文档元信息说明适用模块、创建与更新日期；实测和计划在实施文档分开记录。根 README 和本索引不另存完整业务规则。
