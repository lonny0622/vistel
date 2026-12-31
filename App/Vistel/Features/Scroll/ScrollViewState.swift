import AppKit
import VistelCore

struct ScrollViewState {
    let state: ScrollState
    var pauseLabel = "⌃⌥P"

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
        case .userFinished: ""
        case .confirmedBottom: "已到底部"
        case .probableBottom: "页面未继续滚动，已完成拼接"
        case .durationLimit: "滚动超时，已保留当前长图"
        case .pixelLimit: "已达最大长度，已保留当前长图"
        case .memoryLimit: "图片尺寸较大，已保留当前长图"
        }
    }

    var title: String {
        switch state {
        case .preparing: "准备中"
        case .awaitingTarget: "长截图"
        case .running(let value) where value.mode == .mirror: value.needsOverlap ? "请往回滑" : "向上滑动"
        case .running(let value): value.mode == .automatic ? "自动滚动中" : "向下滚动"
        case .paused: "已暂停"
        case .finalizing: "正在合成"
        case .finished: "已完成"
        case .failed: "已中断"
        case .cancelled: "已取消"
        }
    }

    var hint: String {
        switch state {
        case .awaitingTarget: "请先点击要滚动的窗口"
        case .paused(_, let reason): Self.reason(reason)
        case .failed(let error, _):
            error.code == .permissionDenied ? "需要屏幕录制权限，请在设置中开启" : "生成长图失败，请重试"
        case .running(let progress) where progress.mode == .mirror:
            progress.needsOverlap ? "请往回滑到与预览重叠的位置，拼接会自动恢复" : "鼠标向上拖动投屏，或在手机上向上滑动，画面将自动拼接"
        case .running(let progress):
            progress.mode == .automatic ? "按任意键或 \(pauseLabel) 暂停，直接滚动可改为手动，Esc 退出" : "请向下滚动页面继续拼接"
        default: ""
        }
    }

    private static func reason(_ reason: ScrollPauseReason) -> String {
        switch reason {
        case .user: "可点「继续」恢复自动滚动，或直接手动滚动"
        case .targetChanged: "窗口已切换，切回原窗口后可继续"
        case .ambiguousAlignment: "滚动过快，请稍微往回滚一点"
        case .permissionLost: "录屏权限已断开，可点「完成」保留已截取内容"
        case .layoutChanged: "页面内容有变动，请滚回刚才的位置再继续"
        case .previewUnavailable: "预览刷新异常，可点「继续」重试或先完成"
        case .streamInterrupted: "画面获取中断，可点「继续」重试或先完成"
        }
    }

    var selectionLabel: String {
        guard let image else { return "选区预览" }
        return "已拼 \(image.size.height) px"
    }

    var primary: String? {
        switch state {
        case .awaitingTarget: "开始"
        case .running(let progress): progress.mode == .manual ? "继续" : "暂停"
        case .paused: "继续"
        default: nil
        }
    }
}
