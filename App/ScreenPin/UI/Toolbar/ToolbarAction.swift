import AppKit

enum ToolbarAction: Int, CaseIterable {
    case select, pan, rectangle, ellipse, line, arrow, fit, actualSize, undo, redo, copyImage,
        savePNG, saveJPEG, close

    var mode: CanvasEventRouter.Mode? {
        switch self {
        case .select: .select
        case .pan: .pan
        case .rectangle: .shape(.rectangle)
        case .ellipse: .shape(.ellipse)
        case .line: .shape(.line)
        case .arrow: .shape(.arrow)
        default: nil
        }
    }

    var label: String { definition.0 }
    var symbol: String { definition.1 }

    private var definition: (String, String) {
        switch self {
        case .select: ("选择", "cursorarrow")
        case .pan: ("平移", "hand.raised")
        case .rectangle: ("矩形", "rectangle")
        case .ellipse: ("椭圆", "oval")
        case .line: ("直线", "line.diagonal")
        case .arrow: ("箭头", "arrow.up.right")
        default: commandDefinition
        }
    }
    private var commandDefinition: (String, String) {
        switch self {
        case .fit: ("适应窗口", "arrow.down.right.and.arrow.up.left")
        case .actualSize: ("原始大小 100%", "1.magnifyingglass")
        case .undo: ("撤销", "arrow.uturn.backward")
        case .redo: ("重做", "arrow.uturn.forward")
        case .copyImage: ("复制图片", "doc.on.doc")
        case .savePNG: ("保存 PNG…", "square.and.arrow.down")
        case .saveJPEG: ("保存 JPEG…", "photo")
        default: ("关闭", "xmark")
        }
    }
}
