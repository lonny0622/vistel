import Foundation
import ScreenPinCore

/// A late producer still holds its ID, even if all its leases have been released.
struct ClosedLeaseOwners {
    private struct Key: Hashable {
        let id: UUID
        let generation: UInt64
    }

    private struct Lifetime { weak var identity: TransientIdentity? }

    // Decoded document IDs are not proof of liveness. Only track explicitly opened sources.
    private var documents: Set<DocumentID> = []
    private var transient: [Key: Lifetime] = [:]
    private var nextSweep = 64
    var count: Int { transient.count + documents.count }

    mutating func open(_ id: DocumentID) -> Bool {
        documents.count < Limits.maxDocuments && documents.insert(id).inserted
    }

    mutating func insert(_ owner: LeaseOwner) -> Bool {
        if case .document(let id) = owner { return documents.remove(id) != nil }
        guard let (key, identity) = transientKey(owner), transient[key]?.identity == nil else {
            return false
        }
        if transient.count >= nextSweep {
            transient = transient.filter { $0.value.identity != nil }
            nextSweep = max(64, transient.count * 2)
        }
        transient[key] = Lifetime(identity: identity)
        return true
    }

    func contains(_ owner: LeaseOwner) -> Bool {
        if case .document(let id) = owner { return !documents.contains(id) }
        guard let (key, identity) = transientKey(owner) else { return false }
        return transient[key]?.identity === identity
    }

    private func transientKey(_ owner: LeaseOwner) -> (Key, TransientIdentity)? {
        switch owner {
        case .session(let token):
            return (Key(id: token.id.rawValue, generation: token.generation), token.id.identity)
        case .view(let id): return (Key(id: id.rawValue, generation: 0), id.identity)
        case .operation(let id): return (Key(id: id.rawValue, generation: 0), id.identity)
        case .document: return nil
        }
    }
}

extension ImagePipeline {
    public func openDocument(_ id: DocumentID, source: LeaseID) throws(ScreenPinError)
        -> RasterLease
    {
        guard closedOwners.open(id) else {
            throw ScreenPinError(.resourceLimit, operation: "openRasterDocument")
        }
        do throws(ScreenPinError) { return try retain(source, owner: .document(id)) } catch {
            _ = closedOwners.insert(.document(id))
            throw error
        }
    }
}
