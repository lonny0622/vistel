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

    static func unchanged(_ first: FrameFingerprint, _ next: FrameFingerprint) -> Edges {
        let limit = first.height / 4
        let top = (0..<limit).prefix { first.sameRow($0, as: next) }.count
        let bottom = (0..<limit).prefix { first.sameRow(first.height - 1 - $0, as: next) }.count
        return Edges(top: top, bottom: bottom)
    }
}
