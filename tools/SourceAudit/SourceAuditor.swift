import Foundation
import SwiftParser
import SwiftSyntax

final class SourceAuditor: SyntaxVisitor {
    private let maximumParameters: Int
    private let converter: SourceLocationConverter
    private var imports: Set<String> = []
    private var issues: [AuditIssue] = []

    init(file: SourceFileSyntax, path: String, maximumParameters: Int) {
        self.maximumParameters = maximumParameters
        converter = SourceLocationConverter(fileName: path, tree: file)
        super.init(viewMode: .sourceAccurate)
    }

    static func inspect(path: String, maximumParameters: Int) throws -> FileAudit {
        let source = try String(contentsOfFile: path, encoding: .utf8)
        let file = Parser.parse(source: source)
        let visitor = SourceAuditor(file: file, path: path, maximumParameters: maximumParameters)
        visitor.walk(file)
        visitor.inspectComments(file)
        if file.hasError { visitor.record("syntax", at: file.position) }
        return FileAudit(path: path, imports: visitor.imports.sorted(), issues: visitor.issues)
    }

    private func record(_ rule: String, at position: AbsolutePosition) {
        issues.append(AuditIssue(rule: rule, line: converter.location(for: position).line))
    }

    override func visit(_ node: InitializerDeclSyntax) -> SyntaxVisitorContinueKind {
        if node.signature.parameterClause.parameters.count > maximumParameters {
            record("initializerParameters", at: node.positionAfterSkippingLeadingTrivia)
        }
        return .visitChildren
    }

    override func visit(_ node: ImportDeclSyntax) -> SyntaxVisitorContinueKind {
        if let module = node.path.first?.name.text { imports.insert(module) }
        return .visitChildren
    }

    override func visit(_ node: AttributedTypeSyntax) -> SyntaxVisitorContinueKind {
        let tokens = node.tokens(viewMode: .sourceAccurate).map(\.text)
        if tokens.contains("unchecked") {
            record("uncheckedSendable", at: node.positionAfterSkippingLeadingTrivia)
        }
        return .visitChildren
    }

    override func visit(_ node: AttributeSyntax) -> SyntaxVisitorContinueKind {
        if node.attributeName.trimmedDescription == "preconcurrency" {
            record("preconcurrency", at: node.positionAfterSkippingLeadingTrivia)
        }
        return .visitChildren
    }

    override func visit(_ node: DeclModifierSyntax) -> SyntaxVisitorContinueKind {
        if node.name.text == "nonisolated",
            node.detail?.trimmedDescription.contains("unsafe") == true
        {
            record("unsafeIsolation", at: node.positionAfterSkippingLeadingTrivia)
        }
        return .visitChildren
    }

    override func visit(_ node: TryExprSyntax) -> SyntaxVisitorContinueKind {
        if node.questionOrExclamationMark?.text == "?" {
            record("optionalTry", at: node.positionAfterSkippingLeadingTrivia)
        }
        return .visitChildren
    }

    override func visit(_ node: CatchClauseSyntax) -> SyntaxVisitorContinueKind {
        if node.body.statements.isEmpty {
            record("emptyCatch", at: node.positionAfterSkippingLeadingTrivia)
        }
        return .visitChildren
    }

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        let member = node.calledExpression.as(MemberAccessExprSyntax.self)
        let name =
            member?.declName.baseName.text
            ?? node.calledExpression.as(DeclReferenceExprSyntax.self)?.baseName.text
        if name == "fatalError" || name == "assumeIsolated" {
            record(
                name == "fatalError" ? "fatalError" : "assumeIsolated",
                at: node.positionAfterSkippingLeadingTrivia
            )
        }
        if name == "detached", let base = member?.base {
            let names = base.tokens(viewMode: .sourceAccurate).map(\.text)
            if names.contains("Task") {
                record("detachedTask", at: node.positionAfterSkippingLeadingTrivia)
            }
        }
        return .visitChildren
    }

    private func inspectComments(_ file: SourceFileSyntax) {
        for token in file.tokens(viewMode: .sourceAccurate) {
            inspectTrivia(token.leadingTrivia, at: token.position)
            inspectTrivia(token.trailingTrivia, at: token.endPositionBeforeTrailingTrivia)
        }
    }

    private func inspectTrivia(_ trivia: Trivia, at start: AbsolutePosition) {
        var position = start
        for piece in trivia {
            var text = ""
            piece.write(to: &text)
            switch piece {
            case .lineComment, .blockComment, .docLineComment, .docBlockComment:
                if text.range(
                    of: "^\\s*(?://|/\\*)\\s*swiftlint\\s*:\\s*disable",
                    options: .regularExpression
                ) != nil {
                    record("lintSuppression", at: position)
                }
                if text.range(
                    of: "^\\s*(?://|/\\*)\\s*swift-format-ignore",
                    options: .regularExpression
                ) != nil {
                    record("formatSuppression", at: position)
                }
            default: break
            }
            position = position.advanced(by: text.utf8.count)
        }
    }
}
