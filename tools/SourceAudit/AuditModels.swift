import Foundation

struct AuditRequest: Decodable {
    let paths: [String]
    let maximumParameters: Int
}

struct AuditIssue: Encodable {
    let rule: String
    let line: Int
}

struct FileAudit: Encodable {
    let path: String
    let imports: [String]
    let issues: [AuditIssue]
}
