import Foundation
import Testing
@testable import ParchmentCore

enum JSONRoundTrip {
    static func roundTrip<Value: Codable>(_ value: Value) throws -> Value {
        try JSONDecoder().decode(Value.self, from: JSONEncoder().encode(value))
    }
}

@Suite("Annotations and quoted edits")
struct AnnotationsTests {
    private func sample() -> DocumentAnnotations {
        let anchor = TextAnchor(quote: "500 teams", prefix: "reach ", suffix: " by", offsetHint: 40)
        return DocumentAnnotations(
            documentID: "6F1C2E8A-0000-4000-8000-000000000001",
            threads: [
                CommentThread(
                    id: "t1",
                    anchor: anchor,
                    comments: [
                        Comment(id: "c1", author: .person, body: "Is this realistic?", createdAt: 1_790_000_000),
                        Comment(id: "c2", author: .claudeCode, body: "Lowered to 400.", createdAt: 1_790_000_060)
                    ],
                    toClaude: true
                )
            ],
            suggestions: [
                Suggestion(
                    id: "s1", anchor: anchor, replacement: "400 teams", author: .claudeDesktop,
                    origin: .mcp, note: "Matches last quarter", createdAt: 1_790_000_100
                )
            ],
            placeholders: [
                Placeholder(id: "p1", anchor: TextAnchor(quote: "", prefix: "## Risks\n"), intent: "Risks: what could slip", author: .claudeCode)
            ]
        )
    }

    @Test func roundTripsThroughJSON() throws {
        let annotations = sample()
        #expect(try JSONRoundTrip.roundTrip(annotations) == annotations)
    }

    @Test func refusesFilesFromANewerVersion() {
        let json = Data(#"{"version": 2, "documentID": "x", "threads": []}"#.utf8)
        #expect(throws: DocumentAnnotations.DecodingFailure.newerVersion(2)) {
            try JSONDecoder().decode(DocumentAnnotations.self, from: json)
        }
    }

    @Test func missingListsDecodeAsEmpty() throws {
        let json = Data(#"{"version": 1, "documentID": "x"}"#.utf8)
        let decoded = try JSONDecoder().decode(DocumentAnnotations.self, from: json)
        #expect(decoded.isEmpty)
        #expect(decoded.documentID == "x")
    }

    @Test func threadWaitsForClaudeWhileThePersonSpokeLast() {
        var thread = sample().threads[0]
        #expect(!thread.isWaitingForClaude)
        thread.comments.append(Comment(id: "c3", author: .person, body: "Make it 450", createdAt: 1))
        #expect(thread.isWaitingForClaude)
        thread.isResolved = true
        #expect(!thread.isWaitingForClaude)
        thread.isResolved = false
        thread.toClaude = false
        #expect(!thread.isWaitingForClaude)
    }

    @Test func sidecarNames() {
        #expect(DocumentAnnotations.sidecarName(forFileName: "plan.md") == ".plan.md.parchment")
        #expect(DocumentAnnotations.documentName(forSidecarName: ".plan.md.parchment") == "plan.md")
        #expect(DocumentAnnotations.documentName(forSidecarName: "plan.md") == nil)
        #expect(DocumentAnnotations.documentName(forSidecarName: ".parchment") == nil)
    }

    // MARK: Quoted edits

    private func apply(_ edits: [QuotedEdit], to string: String) -> Result<String, QuotedEdit.IndexedFailure> {
        QuotedEdit.apply(edits, to: MarkdownText(string)).map { String(decoding: $0.text.units, as: UTF16.self) }
    }

    @Test func replacesAndInserts() {
        let result = apply([
            QuotedEdit(find: "500", action: .replace(with: "750")),
            QuotedEdit(find: "## Risks\n", action: .insertAfter("- Legal review\n")),
            QuotedEdit(find: "## Risks", action: .insertBefore("## Goals\n\n"))
        ], to: "Reach 500 teams.\n\n## Risks\n")
        #expect(result == .success("Reach 750 teams.\n\n## Goals\n\n## Risks\n- Legal review\n"))
    }

    @Test func reportsTheChangeItMade() throws {
        let edit = QuotedEdit(find: "b", action: .replace(with: "xyz"))
        let (change, inserted) = try edit.change(in: MarkdownText("abc")).get()
        #expect(inserted == "xyz")
        #expect(change == TextChange(oldRange: .init(location: 1, length: 1), newRange: .init(location: 1, length: 3)))
    }

    @Test func picksTheNthOccurrence() {
        let result = apply([QuotedEdit(find: "[ ]", nth: 2, action: .replace(with: "[x]"))], to: "- [ ] a\n- [ ] b\n")
        #expect(result == .success("- [ ] a\n- [x] b\n"))
    }

    @Test func failsClearly() {
        #expect(apply([QuotedEdit(find: "", action: .replace(with: "x"))], to: "a")
            == .failure(.init(index: 0, failure: .emptyQuote)))
        #expect(apply([QuotedEdit(find: "zzz", action: .replace(with: "x"))], to: "a")
            == .failure(.init(index: 0, failure: .notFound(quote: "zzz"))))
        #expect(apply([QuotedEdit(find: "a", action: .replace(with: "x"))], to: "a a a")
            == .failure(.init(index: 0, failure: .ambiguous(quote: "a", count: 3))))
        #expect(apply([QuotedEdit(find: "a", nth: 4, action: .replace(with: "x"))], to: "a a a")
            == .failure(.init(index: 0, failure: .nthOutOfRange(quote: "a", nth: 4, count: 3))))
    }

    @Test func laterEditsSeeEarlierOnesAndFailureNamesTheEdit() {
        let chained = apply([
            QuotedEdit(find: "one", action: .replace(with: "two")),
            QuotedEdit(find: "two", action: .insertAfter("!"))
        ], to: "one")
        #expect(chained == .success("two!"))

        let failed = apply([
            QuotedEdit(find: "one", action: .replace(with: "two")),
            QuotedEdit(find: "one", action: .insertAfter("!"))
        ], to: "one")
        #expect(failed == .failure(.init(index: 1, failure: .notFound(quote: "one"))))
        if case let .failure(failure) = failed {
            #expect(failure.description.hasPrefix("Edit 2: \"one\" is not in the document."))
        }
    }

    @Test func failureMessagesTellClaudeWhatToDo() {
        #expect(QuotedEdit.Failure.ambiguous(quote: "a", count: 3).description
            == "\"a\" appears 3 times. Quote more words, or pass nth (1 to 3).")
        #expect(QuotedEdit.Failure.nthOutOfRange(quote: "a", nth: 2, count: 1).description
            == "nth is 2 but \"a\" appears 1 time.")
    }
}
