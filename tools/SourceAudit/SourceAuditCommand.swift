import Foundation

@main struct SourceAuditCommand {
    static func main() throws {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        let request = try JSONDecoder().decode(AuditRequest.self, from: input)
        let result = try request.paths.map {
            try SourceAuditor.inspect(path: $0, maximumParameters: request.maximumParameters)
        }
        FileHandle.standardOutput.write(try JSONEncoder().encode(result))
    }
}
