import Foundation
import ScreenPinCore

struct ApplicationDataPaths: Sendable {
    let root: URL
    var settings: URL { root.appending(path: "Settings/settings.json") }
    var recovery: URL { root.appending(path: "Recovery") }

    // Never follow a substituted directory or treat an unreadable entry as absent.
    static func check(_ url: URL, directory: Bool) throws(ScreenPinError) -> Bool {
        do {
            let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
            let expected: FileAttributeType = directory ? .typeDirectory : .typeRegular
            guard attrs[.type] as? FileAttributeType == expected else {
                throw ScreenPinError(.ioFailed, operation: "privatePath")
            }
            return true
        } catch let error as CocoaError
            where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile
        { return false } catch { throw ScreenPinError(.ioFailed, operation: "privatePath") }
    }

    func prepare(_ directory: URL, create: Bool) throws(ScreenPinError) -> Bool {
        for url in [root, directory] where try !Self.check(url, directory: true) {
            guard create else { return false }
            do {
                try FileManager.default.createDirectory(
                    at: url,
                    withIntermediateDirectories: false,
                    attributes: [.posixPermissions: 0o700]
                )
            } catch { throw ScreenPinError(.ioFailed, operation: "privateDirectory") }
        }
        return true
    }
}
