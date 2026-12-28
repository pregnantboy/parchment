import Foundation

/// Three made-up pages to try the Plans window with: one to review, one being built, one finished.
public enum SamplePlans {
    /// Adds the pages in folders of their own. A file that is already there stays as it is.
    public static func add(to folder: URL) throws {
        for page in pages {
            let url = folder.appendingPathComponent(page.path)
            guard !FileManager.default.fileExists(atPath: url.path) else { continue }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(page.text.utf8).write(to: url, options: .atomic)
        }
    }

    static let pages: [(path: String, text: String)] = [
        ("Sample Pantry/offline-lists.md", offlineLists),
        ("Sample Pantry/shared-lists.md", sharedLists),
        ("Sample Trailhead/share-a-trail.md", shareATrail)
    ]

    private static let offlineLists = """
    # Offline lists

    > Lists go blank in the supermarket basement.

    ## Approach

    How should lists work offline?

    | | Save on the phone, sync later (my pick) | Keep the last copy | Full offline database |
    |---|---|---|---|
    | With no signal | Works fully | ❌ Read only | Works fully |
    | Two people editing | Merged by item | Last one wins | Merged for you |
    | Time to build | 2 days | 3 hours | ❌ 2 weeks |
    | To look after | One small table | Nothing new | A sync service |

    ## Steps

    - [ ] Add a small table for unsent edits
    - [ ] Save every tap to the phone first
    - [ ] Send edits in small batches when signal returns
    - [ ] Merge two people's edits, item by item
    - [ ] Show a dot on items not sent yet
    - [ ] Test with two phones in flight mode

    ## Handoff

    - Nothing is built yet. The plan waits for an OK.

    """

    private static let shareATrail = """
    # Share a trail

    > Friends keep asking which path you took.

    ## Approach

    How does the friend open it?

    | | A link that opens a map (chosen) | Share inside the app |
    |---|---|---|
    | Friend needs the app | No | ❌ Yes |
    | Time to build | 2 days | 1 day |

    ## Steps

    - [x] Make a page for one trail
    - [x] Add a share button
    - [x] Hide the start near home
    - [/] Draw a preview for chats
    - [!] Open a link on your own phone
    - [ ] Let people turn a link off

    ## Decisions

    - How does the friend open it? **A link that opens a map** (you)
    - Show where a trail starts? **Not if it's near home**, a shared path could give away where you live (Claude)
    - How long does a link last? **Until you turn it off** (you)

    ## Handoff

    - Branch: `share-trail`. Nothing is pushed.
    - Read first: `web/preview.example`. It draws the picture for chats.
    - Trap: links can't be guessed. Keep it that way.

    """

    private static let sharedLists = """
    # Shared lists

    > One list for the whole flat.

    ## Approach

    How do people join a list?

    | | Invite with a link (chosen) | Invite by email |
    |---|---|---|
    | Joining | One tap | ❌ Needs an account |
    | Time to build | 2 days | 2 days |

    ## Steps

    - [x] Make invite links
    - [x] Show who's on a list
    - [x] Let people leave

    ## Decisions

    - Who can edit a list? **Anyone on it**, flatmates shouldn't need permission to add milk (you)

    ## Handoff

    - Merged. Nothing left to do.

    """
}
