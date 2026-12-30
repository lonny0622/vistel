import Darwin
import Foundation
import OSLog
import ScreenPinCore

enum WriteStep: CaseIterable, Sendable { case create, write, flush, rename }
struct AtomicFileWriter: Sendable {
    var failure: (@Sendable (String, WriteStep) -> Bool)?

    func replace(
        _ data: Data,
        at destination: URL,
        beforeRename: () throws(ScreenPinError) -> Void = {}
    ) throws(ScreenPinError) {
        let temporary = destination.deletingLastPathComponent().appending(path: ".\(UUID()).tmp")
        let name = destination.lastPathComponent
        let directory = open(
            destination.deletingLastPathComponent().path,
            O_RDONLY | O_DIRECTORY | O_NOFOLLOW
        )
        guard directory >= 0 else { throw ScreenPinError(.ioFailed, operation: "openParent") }
        defer { _ = close(directory) }
        try check(name, .create)
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw ScreenPinError(.ioFailed, operation: "openTemporary") }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { _ = unlink(temporary.path) }
        do {
            try check(name, .write)
            try file.write(contentsOf: data)
            try check(name, .flush)
            try file.synchronize()
            try file.close()
        } catch let error as ScreenPinError { throw error } catch {
            throw ScreenPinError(.ioFailed, operation: "replaceFile")
        }
        try beforeRename()
        try check(name, .rename)
        guard rename(temporary.path, destination.path) == 0 else {
            throw ScreenPinError(.ioFailed, operation: "replaceFile")
        }
        // The rename has committed. A sync failure cannot be rolled back as a failed write.
        if fsync(directory) != 0 {
            Logger().warning("Unable to synchronize recovery directory after replacement")
        }
    }

    private func check(_ name: String, _ step: WriteStep) throws(ScreenPinError) {
        guard !Task.isCancelled else { throw ScreenPinError(.cancelled, operation: "replaceFile") }
        if failure?(name, step) == true { throw ScreenPinError(.ioFailed, operation: "diskFault") }
    }
}
