import Foundation
import VistelCore

struct ApplicationDataPaths: Sendable {
    let root: URL
    var settings: URL { root.appending(path: "Settings/settings.json") }
    var recovery: URL { root.appending(path: "Recovery") }

    // Never follow a substituted directory or treat an unreadable entry as absent.
    static func check(_ url: URL, directory: Bool) throws(VistelError) -> Bool {
        do {
            let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
            let expected: FileAttributeType = directory ? .typeDirectory : .typeRegular
            guard attrs[.type] as? FileAttributeType == expected else {
                throw VistelError(.ioFailed, operation: "privatePath")
            }
            return true
        } catch let error as CocoaError
            where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile
        { return false } catch { throw VistelError(.ioFailed, operation: "privatePath") }
    }

    func prepare(_ directory: URL, create: Bool) throws(VistelError) -> Bool {
        for url in [root, directory] where try !Self.check(url, directory: true) {
            guard create else { return false }
            do {
                try FileManager.default.createDirectory(
                    at: url,
                    withIntermediateDirectories: false,
                    attributes: [.posixPermissions: 0o700]
                )
            } catch { throw VistelError(.ioFailed, operation: "privateDirectory") }
        }
        return true
    }
}
