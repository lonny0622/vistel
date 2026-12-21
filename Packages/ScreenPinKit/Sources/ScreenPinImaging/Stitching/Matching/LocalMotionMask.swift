/// Tracks small areas changing at the same scroll position. Never excludes more than 1/8 of the grid.
struct LocalMotionMask {
    private var cells = Set<Int>()
    static let rows = 16

    func includes(row: Int, column: Int, height: Int) -> Bool {
        cells.contains(Self.key(row, column, height))
    }

    private static func key(_ row: Int, _ column: Int, _ height: Int) -> Int {
        row * rows / height * FrameFingerprint.columns + column
    }

    static func changes(from old: FrameFingerprint, to new: FrameFingerprint) -> Self? {
        var result = Self()
        for row in stride(from: 0, to: old.height - 1, by: max(1, old.height / 96)) {
            for column in 0..<FrameFingerprint.columns {
                let before = old.signature(row: row, column: column)
                let after = new.signature(row: row, column: column)
                if before != after {
                    result.cells.insert(key(row, column, old.height))
                    if result.cells.count > rows { return nil }
                }
            }
        }
        return result
    }
}
