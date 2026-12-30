import Darwin
import Foundation
import OSLog
import VistelCore

enum WriteStep: CaseIterable, Sendable { case create, write, flush, rename }
struct AtomicFileWriter: Sendable {
    var failure: (@Sendable (String, WriteStep) -> Bool)?

    func replace(
        _ data: Data,
        at destination: URL,
        beforeRename: () throws(VistelError) -> Void = {}
    ) throws(VistelError) {
        let temporary = destination.deletingLastPathComponent().appending(path: ".\(UUID()).tmp")
        let name = destination.lastPathComponent
        let directory = open(
            destination.deletingLastPathComponent().path,
            O_RDONLY | O_DIRECTORY | O_NOFOLLOW
        )
        guard directory >= 0 else { throw VistelError(.ioFailed, operation: "openParent") }
        defer { _ = close(directory) }
        try check(name, .create)
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw VistelError(.ioFailed, operation: "openTemporary") }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { _ = unlink(temporary.path) }
        do {
            try check(name, .write)
            try file.write(contentsOf: data)
            try check(name, .flush)
            try file.synchronize()
            try file.close()
        } catch let error as VistelError { throw error } catch {
            throw VistelError(.ioFailed, operation: "replaceFile")
        }
        try beforeRename()
        try check(name, .rename)
        guard rename(temporary.path, destination.path) == 0 else {
            throw VistelError(.ioFailed, operation: "replaceFile")
        }
        // The rename has committed. A sync failure cannot be rolled back as a failed write.
        if fsync(directory) != 0 {
            Logger().warning("Unable to synchronize recovery directory after replacement")
        }
    }

    private func check(_ name: String, _ step: WriteStep) throws(VistelError) {
        guard !Task.isCancelled else { throw VistelError(.cancelled, operation: "replaceFile") }
        if failure?(name, step) == true { throw VistelError(.ioFailed, operation: "diskFault") }
    }
}
