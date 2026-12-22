public struct ColorRGBA: Codable, Sendable, Equatable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    public init(red: Double = 1, green: Double = 0, blue: Double = 0, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public var isValid: Bool { [red, green, blue, alpha].allSatisfy { (0...1).contains($0) } }
}

public struct StrokeStyle: Codable, Sendable, Equatable {
    public var color: ColorRGBA
    public var width: Double

    public init(color: ColorRGBA = ColorRGBA(), width: Double = 3) {
        self.color = color
        self.width = width
    }
}

public enum FontChoice: String, Codable, Sendable, Equatable { case system }

public struct TextStyle: Codable, Sendable, Equatable {
    public let font: FontChoice
    public var color: ColorRGBA
    public var size: Double
    public init(color: ColorRGBA = ColorRGBA(), size: Double = 20) {
        self.color = color
        self.size = size
        font = .system
    }
}
