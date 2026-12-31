# Vistel

Vistel 是一款独立 macOS 截图与贴图工具。采用自有源码实现，不依赖 Snipaste 程序、激活信息、工具栏资源或 Qt。项目创建于 2026-12-10。

## 一、当前状态

当前版本为 **1.0.0**（构建号 2），最低系统版本为 macOS 14.4。支持单屏截图、标注、贴图、OCR 选字和长截图。贴图恢复默认关闭，可在设置中开启。

**安装提示**　1.0.0 通用包支持 Apple Silicon 和 Intel，使用临时签名（ad hoc），未经 Apple 公证，Gatekeeper 可能阻止打开。打包时指定 `VISTEL_RELEASE_BUNDLE_ID=com.lonny.vistel`，与开发版和本地验证包分开。首次使用请为 Vistel 授予屏幕录制权限。

按 F1 或点「开始截图」后，单击窗口或桌面空白处选窗或选屏，也可以直接拖动框选。松手即出现悬浮栏，拖左侧把手可移开工具栏。按 B 用荧光笔，按 N 连续编号，按 T 添加文字。双击已有文字可修改，回车完成，Shift + 回车换行。按 O 在原图上拖选文字，⌘C 复制选中文字。双击普通截图复制图片并结束，普通复制保留界面。在贴图上按住 Control 滚动可连续缩放，按住 ⌘ 滚动可连续调节不透明度。鼠标移入贴图时才显示右上操作栏和右下手柄。拖动手柄可固定左上角等比缩放。右上操作栏可置顶、调整不透明度、保存或关闭。右键选「显示编辑工具」可继续标注。长截图完成后就地显示全图。与贴图一样，可用滚轮或捏合缩放，拖动图片移动，双击在全图和原始大小之间切换。 [操作与例外](docs/02-domains/20261210-capture-edit-pin.md#capture)

第一次截图前，在 Vistel「设置」里点「请求录屏权限」。曾拒绝或没有弹窗时点「打开录屏设置」，在「系统设置 → 隐私与安全性」的屏幕录制列表中允许 Vistel。要自动滚动长截图，可点「打开辅助功能设置」。未允许辅助功能时仍可手动滚动。

在「设置」里点击当前快捷键即可录入新组合。若 F1 调节屏幕亮度，请按 Fn + F1。按 Esc 直接退出截图，包括长截图暂停时。点关闭按钮仍可确认退出，勾选「不再提示」即可记住选择。

框选后点「长截图」或按 S，Vistel 核对原窗口后自动滚动。预览顶部显示状态和已拼图像的像素尺寸，底部有「开始/暂停/继续」「完成」「取消」三个按钮。短图在预览中居中，超长时可在预览里向上翻看，滚回底部后继续跟随。滚动期间按其他键可暂停，按键仍可能传给前台应用。直接在选区内滚动即可接管，拼接继续，点「继续」恢复自动滚动。无法确认目标时请按提示激活原窗口。在 Chrome 手动模式或暂停时可右键预览开启[兼容模式](docs/02-domains/20261210-scroll-capture.md#target)，仅本次有效，使用时请保持 Chrome 在前台，鼠标停在网页选区内。

[文档总索引](docs/README.md) 是阅读入口；[实施与验证](docs/06-delivery/20261210-implementation-validation.md) 集中维护 P0—P7 开发计划、checklist、阶段退出条件与验收完成定义。换机继续前阅读[开发交接说明](docs/06-delivery/20261210-developer-handoff.md)。应用使用 AppKit、ScreenCaptureKit、VisionKit 和本地图像处理。

## 二、维护入口

[界面设计稿](design/index.html)与[交接说明](design/DESIGN-HANDOFF.md)提供视觉和交互基准。应用图标、主面板和关于页使用 [B 原稿](design/Vistel/Glass/B-Float/macOS/Default.png)，菜单栏使用[同形单色模板](design/assets/VistelStatus.svg)。功能按钮离线加载随包的 Lucide 图标，许可见 [Lucide-LICENSE.txt](App/Resources/Lucide-LICENSE.txt)。

开发前阅读 [AGENTS.md](AGENTS.md) 和 [文档维护制度](docs/05-governance/20261210-documentation-policy.md)。当前不复制旧项目的二进制、构建链或私人截图。

```sh
python3 scripts/check_docs.py
python3 scripts/check_quality.py
python3 scripts/run_sdk_probe.py
```

以上命令用于文档、工程结构、Swift 规范和 SDK 编译检查。代码交付还需按[工程检查说明](docs/06-delivery/20261210-implementation-validation.md#prepush-check)执行 `python3 scripts/check_quality.py --require-production`，它会构建 Debug 和 Release 验证包，并启动 Debug 测试宿主。[Release 验证包](docs/06-delivery/20261210-implementation-validation.md#p7-release-preview)仅供本地检查，尚未签名分发。质量工具固定版本及准备方式见[编码规范](docs/05-governance/20261210-coding-standards.md#quality)；检查不会自动下载安装。最后一条仅编译探针，不采集屏幕、不发送输入、不申请权限；需要 macOS、Xcode 和可写的临时目录。探针和原始结果属于技术研究，不是应用测试。

## 三、目录边界

用 Xcode 打开 [Vistel.xcodeproj](App/Vistel.xcodeproj)，选择共享方案 `Vistel`。应用和测试目标分别为 `VistelApp` 与 `VistelAppTests`。开发版保留已有 Bundle ID，继续读取原来的设置和贴图恢复目录。

`App/` 保存 macOS 应用与宿主测试，`Packages/VistelKit/` 保存四个 Swift 模块及其测试。`docs/` 保存需求、设计和维护规则，`research/probes/` 保存研究探针，`scripts/` 保存校验入口。 [源码组织规范](docs/01-architecture/20261210-source-layout.md)

## 四、换机继续

项目仓库：[lonny0622/vistel](https://github.com/lonny0622/vistel)。在另一台电脑克隆：

```sh
git clone git@github.com:lonny0622/vistel.git ~/Developer/vistel
cd ~/Developer/vistel
```

随后阅读 [AGENTS.md](AGENTS.md) 和[开发交接](docs/06-delivery/20261210-developer-handoff.md)，先准备环境；应用开发与桌面测试等待用户在目标机器明确开始。
