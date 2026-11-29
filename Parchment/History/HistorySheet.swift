import ParchmentCore
import SwiftUI

/// The document as it was before each change Claude made, newest first, to look at or go back to.
struct HistorySheet: View {
    let controller: EditorController
    @Environment(\.dismiss) private var dismiss
    @State private var selection: SnapshotStore.Snapshot.ID?

    var body: some View {
        let snapshots = Array(controller.history.snapshots.reversed())
        let selected = snapshots.first { $0.id == selection }
        HStack(spacing: 0) {
            List(snapshots, selection: $selection) { snapshot in
                VStack(alignment: .leading, spacing: 2) {
                    Text(Date(timeIntervalSince1970: snapshot.date).formatted(date: .abbreviated, time: .standard))
                        .font(.system(size: 12, weight: .medium))
                    Text("Before \(snapshot.label)")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.parchmentMuted)
                }
                .padding(.vertical, 2)
            }
            .frame(width: 230)
            .overlay {
                if snapshots.isEmpty {
                    Text("Nothing yet. Parchment keeps a copy before each change Claude makes.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.parchmentMuted)
                        .multilineTextAlignment(.center)
                        .padding()
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                if let selected, let text = controller.history.text(of: selected) {
                    Text(changeSummary(from: text))
                        .font(.system(size: 12))
                        .foregroundStyle(Color.parchmentMuted)
                    ScrollView {
                        Text(text)
                            .font(.system(size: 13, design: .serif))
                            .foregroundStyle(Color.parchmentInk)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                    }
                    .background(Color.parchmentPaper, in: RoundedRectangle(cornerRadius: 8))
                    HStack {
                        Spacer()
                        Button("Close") { dismiss() }
                            .keyboardShortcut(.cancelAction)
                        Button("Restore This Version") {
                            controller.restore(text)
                            dismiss()
                        }
                        .keyboardShortcut(.defaultAction)
                    }
                } else {
                    Spacer()
                    Text("Pick a moment on the left to see the document as it was.")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.parchmentMuted)
                        .frame(maxWidth: .infinity)
                    Spacer()
                    HStack {
                        Spacer()
                        Button("Close") { dismiss() }
                            .keyboardShortcut(.cancelAction)
                    }
                }
            }
            .padding(14)
        }
        .frame(width: 760, height: 520)
        .background(Color.parchmentSidebar)
        .onAppear { selection = snapshots.first?.id }
    }

    /// "3 lines differ from now", worked out line by line.
    private func changeSummary(from text: String) -> String {
        let changes = TextChange.lineChanges(from: MarkdownText(text), to: controller.currentText)
        if changes.isEmpty { return "The same as now." }
        return changes.count == 1 ? "1 place differs from now. Restoring can be undone with \u{2318}Z." : "\(changes.count) places differ from now. Restoring can be undone with \u{2318}Z."
    }
}
