import AppKit
import ScreenPinCore

struct ScrollViewState {
    let state: ScrollState

    var running: Bool {
        if case .running = state { return true }
        return false
    }

    var image: CommittedImage? {
        switch state {
        case .running(let value), .paused(let value, _): value.image
        case .finalizing(let image), .failed(_, let image?): image
        default: nil
        }
    }

    static func completion(_ reason: StopReason) -> String {
        switch reason {
        case .userFinished: "长截图"
        case .confirmedBottom: "已到达底部"
        case .probableBottom: "可能已到底，请检查末尾"
        case .durationLimit: "已达 120 秒时限，保留已拼部分"
        case .pixelLimit: "已达图像尺寸上限，保留已拼部分"
        case .memoryLimit: "已达内存上限，保留已拼部分"
        }
    }

    var title: String {
        switch state {
        case .preparing: "正在准备选区"
        case .awaitingTarget: "从当前起点向下截取"
        case .running(let value): value.mode == .automatic ? "正在自动滚动" : "请手动向下滚动"
        case .paused: "已暂停"
        case .finalizing: "正在生成长图"
        case .finished: "长截图已完成"
        case .failed: "无法继续采集"
        case .cancelled: "已放弃"
        }
    }

    var hint: String {
        switch state {
        case .awaitingTarget: "请先点一下目标窗口，再选择开始方式。"
        case .paused(_, let reason): Self.reason(reason)
        case .failed(let error, _):
            error.code == .permissionDenied ? "请在屏笺设置中允许录屏。" : "无法生成文档。请检查可用资源。"
        case .running: "按 ⌃⌥P 暂停，或点击暂停按钮。"
        default: ""
        }
    }

    private static func reason(_ reason: ScrollPauseReason) -> String {
        switch reason {
        case .user: "激活原窗口后可继续，或完成已有部分。"
        case .targetChanged: "目标已变化。请恢复原窗口位置和焦点。"
        case .ambiguousAlignment: "无法对齐。请滚回到与预览重叠的位置。"
        case .permissionLost: "录屏权限已失效。可完成已有部分。"
        case .layoutChanged: "页面布局已变化。请返回原位置。"
        case .streamInterrupted: "采集已中断。可重试或完成已有部分。"
        }
    }

    var selectionLabel: String {
        guard let image else { return "选区参考" }
        return "已拼 \(image.size.height) px"
    }

    var primary: String? {
        switch state {
        case .awaitingTarget: "自动开始"
        case .running: "暂停"
        case .paused: "自动继续"
        default: nil
        }
    }
}
