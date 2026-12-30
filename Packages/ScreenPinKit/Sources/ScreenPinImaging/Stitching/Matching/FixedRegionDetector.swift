/// Only evidence from committed, nonzero displacements counts toward persistent fixed edges.
struct FixedRegionDetector {
    struct Edges: Equatable {
        let top: Int
        let bottom: Int
    }
    private var evidence: [Edges] = []
    var confirmed: Edges? {
        guard evidence.count == 3 else { return nil }
        return Edges(top: evidence.map(\.top).min() ?? 0, bottom: evidence.map(\.bottom).min() ?? 0)
    }

    mutating func record(_ edges: Edges) {
        evidence.append(edges)
        if evidence.count > 3 { evidence.removeFirst() }
    }

    /// Plain margins can grow or shrink as text scrolls in. Only stable, textured
    /// rows establish an edge, and a few pixels of raster jitter are tolerated.
    func isConsistent(_ edges: Edges, with confirmed: Edges, reference: FrameFingerprint) -> Bool {
        let tolerance = min(6, max(2, reference.height / 200))
        func lostDetail(_ current: Int, _ expected: Int, bottom: Bool) -> Bool {
            guard current + tolerance < expected else { return false }
            for offset in current..<(expected - 1) {
                let row = bottom ? reference.height - 1 - offset : offset
                if row + 1 >= reference.height { continue }
                for column in 0..<FrameFingerprint.columns {
                    if reference.signature(row: row, column: column) != 0 { return true }
                }
            }
            return false
        }
        return !lostDetail(edges.top, confirmed.top, bottom: false)
            && !lostDetail(edges.bottom, confirmed.bottom, bottom: true)
    }

    static func unchanged(_ first: FrameFingerprint, _ next: FrameFingerprint) -> Edges {
        let limit = first.height / 4
        let top = (0..<limit).prefix { first.sameRow($0, as: next) }.count
        let bottom = (0..<limit).prefix { first.sameRow(first.height - 1 - $0, as: next) }.count
        return Edges(top: top, bottom: bottom)
    }
}
