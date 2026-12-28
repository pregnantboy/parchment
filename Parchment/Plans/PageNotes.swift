import ParchmentAgent
import ParchmentCore
import SwiftUI

/// What else the page holds, folded: comments whose line has changed, notes for the next
/// conversation, and any part Parchment has no picture for.
struct PageNotes: View {
    let model: PlansModel
    let page: FeaturePage

    var body: some View {
        let answered = model.answeredComments
        let notes = ([page.handoff].compactMap(\.self) + page.otherSections).filter { !$0.body.isEmpty }
        if !answered.isEmpty {
            PageSection(title: "Changed since you commented") {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(answered) { comment in
                        CommentRow(comment: comment, showsQuote: true) { model.remove(comment) }
                    }
                }
            }
        }
        if !notes.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(notes, id: \.self) { section in
                    Fold(title: section == page.handoff ? "Handoff notes" : section.title) {
                        NotesText(text: section.body)
                    } accessory: {
                        CopyButton { model.copy(section.body) } label: { Text("Copy") }
                            .help("Copy these notes")
                    }
                }
            }
        }
    }
}

/// Markdown notes with their bullets, bold and code drawn, a line to a row.
private struct NotesText: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    if line.isBullet {
                        Circle()
                            .fill(Color.softFaint)
                            .frame(width: 5, height: 5)
                            .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2 }
                    }
                    Text(line.words)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.leading, line.indent)
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: 640, alignment: .leading)
    }

    private struct Line {
        var words: AttributedString
        var isBullet: Bool
        var indent: Double
    }

    private var lines: [Line] {
        text.split(whereSeparator: \.isNewline).compactMap { raw in
            let words = raw.drop { $0 == " " || $0 == "\t" }
            guard !words.isEmpty else { return nil }
            let isBullet = words.hasPrefix("- ") || words.hasPrefix("* ")
            let rest = String(isBullet ? words.dropFirst(2) : words.drop { $0 == "#" }.drop { $0 == " " })
            let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
            return Line(
                words: (try? AttributedString(markdown: rest, options: options)) ?? AttributedString(rest),
                isBullet: isBullet,
                indent: Double(min(raw.count - words.count, 8)) * 8
            )
        }
    }
}
