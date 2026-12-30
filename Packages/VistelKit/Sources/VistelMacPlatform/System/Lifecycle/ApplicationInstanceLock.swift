import Darwin
import Foundation
import VistelCore

/// An advisory lock that is released by the OS when the process exits.
public final class ApplicationInstanceLock {
    private let descriptor: Int32

    public init?(url: URL) throws(VistelError) {
        guard url.isFileURL else { throw VistelError(.invalidInput, operation: "instanceLock") }
        let file = open(url.path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, S_IRUSR | S_IWUSR)
        guard file >= 0 else { throw VistelError(.ioFailed, operation: "instanceLock") }
        guard flock(file, LOCK_EX | LOCK_NB) == 0 else {
            let occupied = errno == EWOULDBLOCK
            close(file)
            if occupied { return nil }
            throw VistelError(.ioFailed, operation: "instanceLock")
        }
        descriptor = file
    }

    deinit { close(descriptor) }
}
