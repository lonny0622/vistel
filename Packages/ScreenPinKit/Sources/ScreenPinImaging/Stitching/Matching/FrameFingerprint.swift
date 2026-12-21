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

    func sameRow(_ row: Int, as other: Self) -> Bool {
        let length = width * 4
        let first = row * stride
        let second = row * other.stride
        return bytes[first..<(first + length)].elementsEqual(
            other.bytes[second..<(second + length)]
        )
    }
}
