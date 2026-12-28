import Foundation
import ParchmentCore
import Testing
@testable import ParchmentAgent

private let plan = """
# Print a letter
> Some people still want paper.
## Approach
How do we print?
| | Use the Mac's print | Build our own PDF |
|---|---|---|
| Time to build | 1 day | ❌ 1 week |
## Steps
- [ ] Add a print layout
- [ ] Hide the sidebar
  - [ ] And the toolbar
"""

/// A folder of its own for each test, removed afterwards.
private func withFolder(_ body: (URL) throws -> Void) throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try body(folder.standardizedFileURL)
}

private func write(_ text: String, to path: String, in folder: URL) throws {
    let url = folder.appendingPathComponent(path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
}

@Suite("Page library")
struct PageLibraryTests {
    @Test func groupsPagesByProject() throws {
        try withFolder { folder in
            try write(plan, to: "inkwell/print.md", in: folder)
            try write("# Dark mode\n## Steps\n- [x] Pick colours", to: "inkwell/dark.md", in: folder)
            try write("## Steps\n- [/] Read heights", to: "Trailhead/climb-chart.md", in: folder)
            try write("# Hidden", to: ".test/log.md", in: folder)
            try write("{}", to: "inkwell/notes.json", in: folder)

            var library = PageLibrary(folder: folder)
            let changed1 = library.refresh()
            #expect(changed1)
            let projects = ProjectList(file: folder.appendingPathComponent(".projects.json")).arranged(library.projects)
            #expect(projects.map(\.id) == ["inkwell", "Trailhead"])
            #expect(projects.map { $0.entries.map(\.name) } == [["Dark mode", "Print a letter"], ["climb chart"]])
        }
    }

    @Test func readsOnlyWhatChanged() throws {
        try withFolder { folder in
            try write(plan, to: "inkwell/print.md", in: folder)
            var library = PageLibrary(folder: folder)
            let changed2 = library.refresh()
            #expect(changed2)
            let changed3 = library.refresh()
            #expect(!changed3)

            try write(plan + "\n- [ ] Print five letters", to: "inkwell/print.md", in: folder)
            let changed4 = library.refresh()
            #expect(changed4)
            #expect(library.entries.first?.page.steps.count == 4)

            try FileManager.default.removeItem(at: folder.appendingPathComponent("inkwell/print.md"))
            let changed5 = library.refresh()
            #expect(changed5)
            #expect(library.entries.isEmpty)
        }
    }

    @Test func keepsTheLastGoodVersionOfABrokenFile() throws {
        try withFolder { folder in
            try write(plan, to: "inkwell/print.md", in: folder)
            var library = PageLibrary(folder: folder)
            let changed6 = library.refresh()
            #expect(changed6)
            // The start of a character whose other bytes haven't been written yet.
            let url = folder.appendingPathComponent("inkwell/print.md")
            try Data([0x23, 0x20, 0xE2]).write(to: url)
            let changed7 = library.refresh()
            #expect(!changed7)
            #expect(library.entries.first?.name == "Print a letter")
            try Data("# Print a card".utf8).write(to: url)
            let changed8 = library.refresh()
            #expect(changed8)
            #expect(library.entries.first?.name == "Print a card")
        }
    }

    @Test func theSamplesShowEveryStage() throws {
        try withFolder { folder in
            try write("mine", to: "Sample Pantry/shared-lists.md", in: folder)
            try SamplePlans.add(to: folder)
            // A file the user already had is left alone.
            #expect(try String(contentsOf: folder.appendingPathComponent("Sample Pantry/shared-lists.md"), encoding: .utf8) == "mine")
            try FileManager.default.removeItem(at: folder.appendingPathComponent("Sample Pantry/shared-lists.md"))
            try SamplePlans.add(to: folder)

            var library = PageLibrary(folder: folder)
            library.refresh()
            #expect(library.projects.count == 2)
            #expect(library.entries.filter(\.page.isUnderReview).count == 1)
            #expect(library.entries.filter { $0.page.status == .waiting }.count == 1)
            #expect(library.entries.filter { $0.page.status == .finished }.map(\.name) == ["Shared lists"])
            #expect(library.entries.allSatisfy { $0.page.approach?.pick == 0 && $0.page.handoff != nil })
        }
    }

    @Test func aMissingFolderIsEmpty() {
        var library = PageLibrary(folder: URL(fileURLWithPath: "/nowhere/Parchment"))
        let changed9 = library.refresh()
        #expect(!changed9)
        #expect(library.projects.isEmpty)
    }
}

@Suite("Project list")
struct ProjectListTests {
    /// Three projects and a page beside them, with the list's file out of their way.
    private func withProjects(_ body: (PageLibrary, URL) throws -> Void) throws {
        try withFolder { folder in
            for page in ["inkwell/print.md", "Trailhead/climb.md", "pantry/lists.md", "loose.md"] {
                try write(plan, to: page, in: folder)
            }
            var library = PageLibrary(folder: folder)
            library.refresh()
            try body(library, folder.appendingPathComponent(".support/projects.json"))
        }
    }

    @Test func keepsNamesOrderAndHiddenOnes() throws {
        try withProjects { library, file in
            var list = ProjectList(file: file)
            #expect(list.arranged(library.projects).map(list.name(of:)) == ["inkwell", "pantry", "Parchment", "Trailhead"])

            try list.arrange(["Trailhead", "inkwell"])
            try list.rename("pantry", to: "  Weekly   shop ")
            try list.setHidden(true, "inkwell")
            list = ProjectList(file: file)
            // The two that were never placed follow by name.
            #expect(list.arranged(library.projects).map(list.name(of:)) == ["Trailhead", "inkwell", "Parchment", "Weekly shop"])
            #expect(library.projects.filter { list.isHidden($0.id) }.map(\.id) == ["inkwell"])

            try list.rename("pantry", to: " ")
            #expect(list.name(ofFolder: "pantry") == "pantry")
        }
    }

    @Test func aProjectThatIsAwayKeepsItsPlace() throws {
        try withProjects { library, file in
            var list = ProjectList(file: file)
            try list.arrange(["pantry", "Trailhead", "inkwell"])
            try list.arrange(["inkwell", "Trailhead"])
            #expect(list.arranged(library.projects).map(\.id) == ["inkwell", "Trailhead", "pantry", ""])
        }
    }

    @Test func aRemovedProjectCanComeBackAndShow() throws {
        try withProjects { library, file in
            var list = ProjectList(file: file)
            try list.rename("inkwell", to: "Inkwell app")
            try list.setHidden(true, "inkwell")
            try list.removed("inkwell")
            #expect(!list.isHidden("inkwell"))
            #expect(list.name(ofFolder: "inkwell") == "Inkwell app")
        }
    }

    @Test func removingTakesAFolderOrOnlyTheLoosePages() throws {
        try withProjects { library, _ in
            let files = library.projects.map { ($0.id, library.files(of: $0).map(\.path)) }
            #expect(files.first { $0.0 == "inkwell" }?.1 == [library.folder.appendingPathComponent("inkwell").path])
            // Never the whole of ~/Parchment.
            #expect(files.first { $0.0.isEmpty }?.1 == [library.folder.appendingPathComponent("loose.md").path])
        }
    }

    @Test func readsAFileWithPartsMissing() throws {
        try withProjects { library, file in
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(#"{"order": ["pantry", "pantry"]}"#.utf8).write(to: file)
            #expect(ProjectList(file: file).arranged(library.projects).first?.id == "pantry")
            try Data("not json".utf8).write(to: file)
            #expect(ProjectList(file: file).arranged(library.projects).first?.id == "inkwell")
        }
    }
}

@Suite("Plan comments")
struct PlanCommentTests {
    private let page = FeaturePage(plan)

    @Test func aCommentFollowsItsLine() throws {
        let comment = try #require(PlanComment(" Simpler \n", on: .step(1), of: page))
        #expect(comment.text == "Simpler")
        let moved = FeaturePage(plan.replacingOccurrences(of: "- [ ] Add", with: "- [ ] Pick paper\n- [ ] Add"))
        #expect(comment.line(in: moved) == .step(2))
        let rewritten = FeaturePage(plan.replacingOccurrences(of: "Hide the sidebar", with: "Print the letter only"))
        #expect(comment.line(in: rewritten) == nil)
    }

    @Test func aCellIsKnownByItsOptionAndRow() throws {
        let line = FeaturePage.Line.cell(option: 1, criterion: 0)
        let comment = try #require(PlanComment("Why?", on: line, of: page))
        #expect(comment.line(in: page) == line)
        #expect(comment.line(in: FeaturePage(plan.replacingOccurrences(of: "1 week", with: "3 days"))) == nil)
    }

    @Test func nothingToSayIsNoComment() {
        #expect(PlanComment("  \n", on: .step(0), of: page) == nil)
        #expect(PlanComment("Why?", on: .step(9), of: page) == nil)
    }

    @Test func theMessageNamesEachLineInPageOrder() throws {
        let comments = try [
            #require(PlanComment("Drop it", on: .step(2), of: page)),
            #require(PlanComment("Simpler", on: .step(1), of: page)),
            #require(PlanComment("Why so long?", on: .cell(option: 1, criterion: 0), of: page)),
            #require(PlanComment("Go with this", on: .option(1), of: page))
        ]
        #expect(PlanComment.message(comments, page: page, path: "~/Parchment/inkwell/print.md") == """
        My comments on the plan in ~/Parchment/inkwell/print.md:

        - Option, "Build our own PDF": Go with this
        - Build our own PDF, Time to build, "1 week": Why so long?
        - Step 2, "Hide the sidebar": Simpler
        - Sub-step, "And the toolbar": Drop it

        Take them one at a time and change the page as you go.
        """)
    }

    @Test func commentsSurviveARestart() throws {
        try withFolder { folder in
            let file = folder.appendingPathComponent("Support/comments.json")
            let url = folder.appendingPathComponent("print.md")
            let first = try #require(PlanComment("Simpler", on: .step(0), of: page))
            let second = try #require(PlanComment("Why?", on: .cell(option: 0, criterion: 0), of: page))
            var store = CommentStore(file: file)
            try store.add(first, to: url)
            try store.add(second, to: url)
            #expect(CommentStore(file: file)[url] == [first, second])

            try store.remove(first.id, from: url)
            #expect(CommentStore(file: file)[url] == [second])
        }
    }

    @Test func anUnreadableFileIsSetAside() throws {
        try withFolder { folder in
            let file = folder.appendingPathComponent("comments.json")
            try Data("not json".utf8).write(to: file)
            #expect(CommentStore(file: file)[folder].isEmpty)
            let aside = folder.appendingPathComponent("comments.unreadable.json")
            #expect(try String(contentsOf: aside, encoding: .utf8) == "not json")
        }
    }
}
