/// A finite positive rectangle in global AppKit points with a bottom-left origin.
public struct ScreenRect: Codable, Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(x: Double, y: Double, width: Double, height: Double) throws(ScreenPinError) {
        guard width > 0, height > 0, x.isFinite, y.isFinite, (x + width).isFinite,
            (y + height).isFinite
        else { throw ScreenPinError(.invalidInput, operation: "screenFrame") }
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public func contains(x pointX: Double, y pointY: Double) -> Bool {
        pointX >= x && pointX < x + width && pointY >= y && pointY < y + height
    }
}

extension ScreenRect {
    private enum CodingKeys: String, CodingKey { case x, y, width, height }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            x: values.decode(Double.self, forKey: .x),
            y: values.decode(Double.self, forKey: .y),
            width: values.decode(Double.self, forKey: .width),
            height: values.decode(Double.self, forKey: .height)
        )
    }
}
