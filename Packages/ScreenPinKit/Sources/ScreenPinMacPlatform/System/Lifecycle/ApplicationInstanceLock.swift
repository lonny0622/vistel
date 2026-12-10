import Darwin
import Foundation
import ScreenPinCore

/// An advisory lock that is released by the OS when the process exits.
public final class ApplicationInstanceLock {
    private let descriptor: Int32

    public init?(url: URL) throws(ScreenPinError) {
        guard url.isFileURL else { throw ScreenPinError(.invalidInput, operation: "instanceLock") }
        let file = open(url.path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, S_IRUSR | S_IWUSR)
        guard file >= 0 else { throw ScreenPinError(.ioFailed, operation: "instanceLock") }
        guard flock(file, LOCK_EX | LOCK_NB) == 0 else {
            let occupied = errno == EWOULDBLOCK
            close(file)
            if occupied { return nil }
            throw ScreenPinError(.ioFailed, operation: "instanceLock")
        }
        descriptor = file
    }

    deinit { close(descriptor) }
}
