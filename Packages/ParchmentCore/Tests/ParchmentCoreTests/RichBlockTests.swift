import Testing
@testable import ParchmentCore

@Suite("Rich blocks")
struct RichBlockTests {
    private func blocks(_ string: String) -> [RichBlock] {
        let text = MarkdownText(string)
        return RichBlock.blocks(in: MarkdownParser.lines(in: text), text: text)
    }

    @Test func findsClosedRichFencesOnly() {
        let found = blocks("# T\n\n```mermaid\ngraph TD\nA-->B\n```\n\n```swift\nlet x = 1\n```\n\n```csv\na,b\n```\n\n```chart\nopen")
        #expect(found.map(\.kind) == [.mermaid, .csv])
        #expect(found[0].source == "graph TD\nA-->B")
        #expect(found[0].lines == 2...5)
        #expect(found[1].source == "a,b")
    }

    @Test func mathFenceAliases() {
        #expect(blocks("```math\nE=mc^2\n```").first?.kind == .latex)
        #expect(blocks("```tex\nx\n```").first?.kind == .latex)
        #expect(blocks("```latex\n```").first?.source == "")
    }

    @Test func blockRangeCoversBothFences() {
        let string = "x\n```csv\na\n```\ny"
        let found = blocks(string)
        let text = MarkdownText(string)
        #expect(text.string(in: found[0].range) == "```csv\na\n```")
    }

    @Test func csvHandlesQuotesAndEmptyLines() {
        #expect(CSV.rows("name, age\n\"Doe, Jane\",41\n\n\"say \"\"hi\"\"\",7") == [
            ["name", "age"], ["Doe, Jane", "41"], ["say \"hi\"", "7"]
        ])
        #expect(CSV.rows("a\r\nb\r\n") == [["a"], ["b"]])
        #expect(CSV.rows("\"multi\nline\",x") == [["multi\nline", "x"]])
    }

    @Test func chartReadsTypeLabelsAndSeries() throws {
        let spec = try ChartSpec.parse("type: line\nMonth,Visits,Signups\nJan,1 200,40\nFeb,1500,\nMar,abc,55").get()
        #expect(spec.style == .line)
        #expect(spec.labelTitle == "Month")
        #expect(spec.labels == ["Jan", "Feb", "Mar"])
        #expect(spec.series.map(\.name) == ["Visits", "Signups"])
        #expect(spec.series[0].values == [1200, 1500, nil])
        #expect(spec.series[1].values == [40, nil, 55])

        #expect(try ChartSpec.parse("A,B\nx,1").get().style == .bar)
        #expect(ChartSpec.parse("type: pie\nA,B\nx,1") == .failure(.unknownType("pie")))
        #expect(ChartSpec.parse("A,B") == .failure(.noData))
        #expect(ChartSpec.parse("A\nx") == .failure(.noSeries))
    }
}
