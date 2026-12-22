import Darwin
import Foundation
import ScreenPinCore

enum AtomicFileWriter {
    static func replace(_ data: Data, at destination: URL) throws(ScreenPinError) {
        let temporary = destination.deletingLastPathComponent().appending(path: ".\(UUID()).tmp")
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw ScreenPinError(.ioFailed, operation: "openTemporary") }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { _ = unlink(temporary.path) }
        do {
            try file.write(contentsOf: data)
            try file.synchronize()
            try file.close()
            try Task.checkCancellation()
            guard rename(temporary.path, destination.path) == 0 else {
                throw ScreenPinError(.ioFailed, operation: "replaceFile")
            }
        } catch is CancellationError {
            throw ScreenPinError(.cancelled, operation: "replaceFile")
        } catch { throw ScreenPinError(.ioFailed, operation: "replaceFile") }
    }
}
