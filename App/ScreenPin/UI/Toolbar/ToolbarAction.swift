import AppKit

enum ToolbarAction: Int, CaseIterable {
    case select, pan, rectangle, ellipse, line, arrow, pen, text, mosaic, crop, zoomOut, zoomIn,
        fit, actualSize, ocr, scrollCapture, undo, redo, pin, copyImage, savePNG, saveJPEG, close

    var mode: CanvasEventRouter.Mode? {
        switch self {
        case .select: .select
        case .pan: .pan
        case .rectangle: .shape(.rectangle)
        case .ellipse: .shape(.ellipse)
        case .line: .shape(.line)
        case .arrow: .shape(.arrow)
        default: extendedMode
        }
    }
    private var extendedMode: CanvasEventRouter.Mode? {
        switch self {
        case .ocr: .ocr
        case .crop: .crop
        case .pen: .pen
        case .text: .text
        case .mosaic: .mosaic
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
        default: extraDefinition
        }
    }
    private var extraDefinition: (String, String) {
        switch self {
        case .pin: ("转为贴图", "pin")
        case .crop: ("裁剪，再按确认", "crop")
        case .zoomOut: ("缩小", "minus.magnifyingglass")
        case .zoomIn: ("放大", "plus.magnifyingglass")
        case .pen: ("画笔", "pencil")
        case .text: ("文字", "textformat")
        case .mosaic: ("马赛克，仅处理底图", "square.grid.3x3.fill")
        default: analysisDefinition
        }
    }
    private var analysisDefinition: (String, String) {
        switch self {
        case .ocr: ("识别文字", "text.viewfinder")
        case .scrollCapture: ("长截图", "arrow.up.and.down.square")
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
