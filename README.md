# Snaprill · 屏笺

Snaprill（屏笺）是一款独立 macOS 截图与贴图工具。此前技术工作名为 ScreenPin，当前设计的目录、target 和类型名继续沿用该技术名。采用自有源码实现，不依赖 Snipaste 程序、激活信息、工具栏资源或 Qt。项目创建于 2026-12-10。

## 一、当前状态

当前为 macOS 开发版，正在做回归验证，尚未正式发行。支持单屏截图、标注、贴图、OCR 选字和长截图。贴图恢复默认关闭，可在设置中开启。

按 F1 或点「截图」后，单击窗口或桌面空白处选窗或选屏，也可以直接拖动框选。松手即出现悬浮栏，拖左侧把手可移开工具栏。按 O 在原图上拖选文字，⌘C 复制选中文字。双击截图复制图片并结束，普通复制保留界面。贴图右键可单独调整不透明度。查看长图时，普通鼠标滚轮缩放，按住 Option 滚动可平移。 [操作与例外](docs/02-domains/20261210-capture-edit-pin.md#capture)

第一次截图前，在屏笺「设置」里点「请求录屏权限」。曾拒绝或没有弹窗时点「打开录屏设置」，在「系统设置 → 隐私与安全性」的屏幕录制列表中允许屏笺。要自动滚动长截图，可点「打开辅助功能设置」。未允许辅助功能时仍可手动滚动。

在「设置」里点击当前快捷键即可录入新组合。若 F1 调节屏幕亮度，请按 Fn + F1。按 Esc 直接退出截图，包括长截图暂停时。点关闭按钮仍可确认退出，勾选「不再提示」即可记住选择。

框选后点「长截图」或按 S，屏笺核对原窗口后自动滚动。预览底部只有「暂停/继续」「完成」「取消」。滚动期间按其他键可暂停，按键仍可能传给前台应用。直接在选区内滚动即可接管，拼接继续，点「继续」恢复自动滚动。无法确认目标时请按提示激活原窗口。在 Chrome 手动模式或暂停时可右键预览开启[兼容模式](docs/02-domains/20261210-scroll-capture.md#target)，仅本次有效，使用时请保持 Chrome 在前台，鼠标停在网页选区内。

[文档总索引](docs/README.md) 是阅读入口；[实施与验证](docs/06-delivery/20261210-implementation-validation.md) 集中维护 P0—P7 开发计划、checklist、阶段退出条件与验收完成定义。换机继续前阅读[开发交接说明](docs/06-delivery/20261210-developer-handoff.md)。应用使用 AppKit、ScreenCaptureKit、VisionKit 和本地图像处理。

## 二、维护入口

开发前阅读 [AGENTS.md](AGENTS.md) 和 [文档维护制度](docs/05-governance/20261210-documentation-policy.md)。当前不复制旧项目的二进制、构建链或私人截图。

```sh
python3 scripts/check_docs.py
python3 scripts/check_quality.py
python3 scripts/run_sdk_probe.py
```

以上命令用于文档、工程结构、Swift 规范和 SDK 编译检查。代码交付还需按[工程检查说明](docs/06-delivery/20261210-implementation-validation.md#prepush-check)执行 `python3 scripts/check_quality.py --require-production`，它会构建 Debug 和 Release 验证包，并启动 Debug 测试宿主。[Release 验证包](docs/06-delivery/20261210-implementation-validation.md#p7-release-preview)仅供本地检查，尚未签名分发。质量工具固定版本及准备方式见[编码规范](docs/05-governance/20261210-coding-standards.md#quality)；检查不会自动下载安装。最后一条仅编译探针，不采集屏幕、不发送输入、不申请权限；需要 macOS、Xcode 和可写的临时目录。探针和原始结果属于技术研究，不是应用测试。

## 三、目录边界

`App/` 保存 macOS 应用与宿主测试，`Packages/ScreenPinKit/` 保存四个 Swift 模块及其测试。`docs/` 保存需求、设计和维护规则，`research/probes/` 保存研究探针，`scripts/` 保存校验入口。 [源码组织规范](docs/01-architecture/20261210-source-layout.md)

## 四、换机继续

项目仓库：[lonny0622/snaprill](https://github.com/lonny0622/snaprill)。在另一台电脑克隆：

```sh
git clone git@github.com:lonny0622/snaprill.git ~/Developer/snaprill
cd ~/Developer/snaprill
```

随后阅读 [AGENTS.md](AGENTS.md) 和[开发交接](docs/06-delivery/20261210-developer-handoff.md)，先准备环境；应用开发与桌面测试等待用户在目标机器明确开始。
