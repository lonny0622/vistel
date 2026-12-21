# Snaprill · 屏笺

Snaprill（屏笺）是一款独立 macOS 截图与贴图工具。此前技术工作名为 ScreenPin，当前设计的目录、target 和类型名继续沿用该技术名。采用自有源码实现，不依赖 Snipaste 程序、激活信息、工具栏资源或 Qt。项目创建于 2026-12-10。

## 一、当前状态

本仓库已有技术选型、架构设计、独立研究探针及 P1 macOS 工程。当前源码包含菜单栏、权限设置、冻结截图、编辑与贴图、OCR 选字及长截图入口。真实桌面验证和发布状态见实施与验证。用户已确认独立重写、完整基础工具栏、贴图恢复可配置且默认关闭、每次仅截一个显示器。实际进度以实施与验证记录为准。

[文档总索引](docs/README.md) 是阅读入口；[实施与验证](docs/06-delivery/20261210-implementation-validation.md) 集中维护 P0—P7 开发计划、checklist、阶段退出条件与验收完成定义。换机继续前阅读[开发交接说明](docs/06-delivery/20261210-developer-handoff.md)。设计涉及 AppKit、SwiftUI、ScreenCaptureKit、VisionKit 和本地图片处理。

## 二、维护入口

开发前阅读 [AGENTS.md](AGENTS.md) 和 [文档维护制度](docs/05-governance/20261210-documentation-policy.md)。当前不复制旧项目的二进制、构建链或私人截图。

```sh
python3 scripts/check_docs.py
python3 scripts/check_quality.py
python3 scripts/run_sdk_probe.py
```

依次核验文档、工程结构及 Swift 格式/复杂度，再编译 SDK API 探针。质量工具固定版本及准备方式见[编码规范](docs/05-governance/20261210-coding-standards.md#quality)；检查不会自动下载安装。最后一条仅编译探针，不采集屏幕、不发送输入、不申请权限；需要 macOS、Xcode 和可写的临时目录。探针和原始结果属于技术研究，不是应用测试。

## 三、目录边界

`App/` 保存 macOS 应用与宿主测试，`Packages/ScreenPinKit/` 保存四个 Swift 模块及其测试。`docs/` 保存需求、设计和维护规则，`research/probes/` 保存研究探针，`scripts/` 保存校验入口。 [源码组织规范](docs/01-architecture/20261210-source-layout.md)

## 四、换机继续

项目仓库：[lonny0622/snaprill](https://github.com/lonny0622/snaprill)。在另一台电脑克隆：

```sh
git clone git@github.com:lonny0622/snaprill.git ~/Developer/snaprill
cd ~/Developer/snaprill
```

随后阅读 [AGENTS.md](AGENTS.md) 和[开发交接](docs/06-delivery/20261210-developer-handoff.md)，先准备环境；应用开发与桌面测试等待用户在目标机器明确开始。
