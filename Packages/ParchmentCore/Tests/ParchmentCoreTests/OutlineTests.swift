import Testing
@testable import ParchmentCore

@Suite("Outline")
struct OutlineTests {
    @Test func outlineSkipsCodeAndCleansTitles() {
        let text = MarkdownText("# One\n```\n# not\n```\n## **Two** ##\n###")
        let headings = OutlineHeading.headings(in: MarkdownParser.lines(in: text), text: text)
        #expect(headings.map(\.title) == ["One", "Two"])
        #expect(headings.map(\.level) == [1, 2])
    }
}
