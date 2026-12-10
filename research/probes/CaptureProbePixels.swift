import AppKit

struct ProbeRGB {
    let red: UInt8
    let green: UInt8
    let blue: UInt8

    var appKitColor: NSColor {
        NSColor(
            srgbRed: CGFloat(red) / 255,
            green: CGFloat(green) / 255,
            blue: CGFloat(blue) / 255,
            alpha: 1
        )
    }

    func matches(_ other: Self) -> Bool {
        abs(Int(red) - Int(other.red)) <= 28 && abs(Int(green) - Int(other.green)) <= 28
            && abs(Int(blue) - Int(other.blue)) <= 28
    }
}

enum CaptureProbePixels {
    static let gridSize = 8
    static let marker = ProbeRGB(red: 255, green: 255, blue: 255)
    private static let colors = [
        ProbeRGB(red: 224, green: 32, blue: 32), ProbeRGB(red: 32, green: 192, blue: 32),
        ProbeRGB(red: 32, green: 64, blue: 224), ProbeRGB(red: 224, green: 160, blue: 32),
        ProbeRGB(red: 160, green: 32, blue: 192), ProbeRGB(red: 32, green: 192, blue: 192),
        ProbeRGB(red: 144, green: 80, blue: 48),
    ]

    static func expectedColor(at point: CGPoint, in display: CGRect, phase: Int) -> ProbeRGB {
        let column = Int(point.x / display.width * CGFloat(gridSize))
        let row = Int(point.y / display.height * CGFloat(gridSize))
        return colors[(column + 3 * row + phase) % colors.count]
    }

    static func samplePoints(in region: CGRect) -> [CGPoint] {
        [0.16, 0.48, 0.81].flatMap { row in
            [0.17, 0.53, 0.84].map { column in
                CGPoint(
                    x: region.minX + column * region.width,
                    y: region.minY + row * region.height
                )
            }
        }
    }

    static func checkSize(_ image: CGImage, region: CGRect, scale: CGFloat) throws {
        let width = Int(ceil(region.width * scale))
        let height = Int(ceil(region.height * scale))
        guard image.width == width, image.height == height else {
            throw CaptureProbeFailure(
                "Expected \(width)x\(height) px, got \(image.width)x\(image.height) px"
            )
        }
    }

    static func matches(_ image: CGImage, region: CGRect, point: CGPoint, color: ProbeRGB) -> Bool {
        let x = ((point.x - region.minX) / region.width * CGFloat(image.width)).rounded(.down)
        let y = ((point.y - region.minY) / region.height * CGFloat(image.height)).rounded(.down)
        guard let pixel = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)),
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
        else { return false }

        var rgba = [UInt8](repeating: 0, count: 4)
        return rgba.withUnsafeMutableBytes { bytes in
            guard
                let context = CGContext(
                    data: bytes.baseAddress,
                    width: 1,
                    height: 1,
                    bitsPerComponent: 8,
                    bytesPerRow: 4,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )
            else { return false }
            context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return color.matches(ProbeRGB(red: bytes[0], green: bytes[1], blue: bytes[2]))
        }
    }
}
