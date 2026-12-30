import AppKit

enum ToolbarAction: Int, CaseIterable {
    case select, pan, rectangle, ellipse, line, arrow, pen, highlighter, number, text, mosaic, crop,
        zoomOut, zoomIn, fit, actualSize, ocr, scrollCapture, undo, redo, pin, copyImage, savePNG,
        saveJPEG, close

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
        case .highlighter: .highlighter
        case .number: .number
        case .text: .text
        case .mosaic: .mosaic
        default: nil
        }
    }

    var label: String { definition.0 }
    var symbol: String { definition.1 }

    private var definition: (String, String) {
        switch self {
        case .select: ("选择", "mouse-pointer-2")
        case .pan: ("平移", "hand")
        case .rectangle: ("矩形", "rectangle-horizontal")
        case .ellipse: ("椭圆", "circle")
        case .line: ("直线", "slash")
        case .arrow: ("箭头", "arrow-up-right")
        default: extraDefinition
        }
    }
    private var extraDefinition: (String, String) {
        switch self {
        case .pin: ("转为贴图", "pin")
        case .crop: ("裁剪", "crop")
        case .zoomOut: ("缩小", "zoom-out")
        case .zoomIn: ("放大", "zoom-in")
        case .pen: ("画笔", "pen-line")
        case .highlighter: ("荧光笔", "highlighter")
        case .number: ("序号标注", "list-ordered")
        case .text: ("文字", "type")
        case .mosaic: ("马赛克", "mosaic")
        default: analysisDefinition
        }
    }
    private var analysisDefinition: (String, String) {
        switch self {
        case .ocr: ("识别文字", "scan-text")
        case .scrollCapture: ("长截图", "rectangle-vertical-arrow-down")
        default: commandDefinition
        }
    }
    private var commandDefinition: (String, String) {
        switch self {
        case .fit: ("适应窗口", "maximize-2")
        case .actualSize: ("原始大小 100%", "scan")
        case .undo: ("撤销", "undo-2")
        case .redo: ("重做", "redo-2")
        case .copyImage: ("复制图片", "copy")
        case .savePNG: ("保存 PNG…", "download")
        case .saveJPEG: ("保存 JPEG…", "file-image")
        default: ("关闭", "x")
        }
    }
}
