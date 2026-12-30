import Foundation

/// An eight-column grid of luminance gradients sampled directly in the original pixel grid.
/// This view is valid only during the backing Data.withUnsafeBytes call.
struct FrameFingerprint {
    static let columns = 8
    let bytes: UnsafeRawBufferPointer
    let stride: Int
    let width: Int
    let height: Int

    func signature(row: Int, column: Int) -> Int {
        let start = row * stride + (2 * column + 1) * width / (2 * Self.columns) * 4
        let center = luma(start)
        let horizontal = luma(start + 4) - center
        let vertical = luma(start + stride) - center
        let diagonal = luma(start + stride + 4) - center
        guard max(abs(horizontal), abs(vertical), abs(diagonal)) >= 12 else { return 0 }
        return (((center * 512 + horizontal + 256) * 512 + vertical + 256) * 512 + diagonal + 256)
    }

    func luma(_ offset: Int) -> Int {
        (Int(bytes[offset]) * 77 + Int(bytes[offset + 1]) * 150 + Int(bytes[offset + 2]) * 29) >> 8
    }

    /// Recheck only existing edge samples. Rasterization may round glyph edges differently.
    func similarEdge(row: Int, column: Int, to other: Self, at target: Int) -> Bool {
        let x = (2 * column + 1) * width / (2 * Self.columns) * 4
        let first = row * stride + x
        let second = target * other.stride + x
        return abs(luma(first) - other.luma(second)) <= 2
            && abs(luma(first + 4) - other.luma(second + 4)) <= 2
            && abs(luma(first + stride) - other.luma(second + other.stride)) <= 2
            && abs(luma(first + stride + 4) - other.luma(second + other.stride + 4)) <= 2
    }

    func sameRow(_ row: Int, as other: Self) -> Bool {
        guard row >= 0, row < height, row < other.height, width > 0, width == other.width,
            stride > 0, other.stride > 0, width <= min(stride, other.stride) / 4,
            row < bytes.count / stride, row < other.bytes.count / other.stride,
            let lhs = bytes.baseAddress, let rhs = other.bytes.baseAddress
        else { return false }
        return memcmp(
            lhs.advanced(by: row * stride),
            rhs.advanced(by: row * other.stride),
            width * 4
        ) == 0
    }
}
