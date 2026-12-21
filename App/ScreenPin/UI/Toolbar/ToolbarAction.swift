import AppKit

enum ToolbarAction: Int, CaseIterable {
    case select, pan, fit, actualSize, copyImage, savePNG, saveJPEG, close

    var label: String {
        switch self {
        case .select: "选择"
        case .pan: "平移"
        case .fit: "适应窗口"
        case .actualSize: "原始大小 100%"
        case .copyImage: "复制图片"
        case .savePNG: "保存 PNG…"
        case .saveJPEG: "保存 JPEG…"
        case .close: "关闭"
        }
    }

    var symbol: String {
        switch self {
        case .select: "cursorarrow"
        case .pan: "hand.raised"
        case .fit: "arrow.down.right.and.arrow.up.left"
        case .actualSize: "1.magnifyingglass"
        case .copyImage: "doc.on.doc"
        case .savePNG: "square.and.arrow.down"
        case .saveJPEG: "photo"
        case .close: "xmark"
        }
    }
}
