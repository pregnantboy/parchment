/// Made-up pages in the shape Claude writes them.
enum FeaturePageSamples {
    /// Everything is built, and one step waits on the user.
    static let offlineLists = #"""
    # Offline lists

    > So lists still open in the supermarket basement.

    ## Approach

    **Where does a list live while there's no signal?** Phones lose signal for minutes at a time.

    | | Save on the phone (chosen) | Keep the last copy |
    |---|---|---|
    | With no signal | Works fully | ❌ "Read only" until it's back |
    | Work | Two days | Three hours |
    | When it fails | A dot on unsent items | Shows an old list |

    ## Steps

    - [x] Add a table for unsent edits
    - [x] Save every tap to the phone first
    - [x] Send edits when signal returns
    - [x] Merge two people's edits
    - [!] Run `make migrate-lists` to add the new table
    - [ ] Try it with two phones in flight mode

    ## Decisions

    - Where does a list live offline? **On the phone** (you)
    - Two people rename an item? **The newest name stays, after 5 seconds** (you)
    - How are edits sent? **One batch at a time** (Claude)
    - Where do unsent edits go? **A new `unsent_edits` table, so nothing is lost** (Claude)

    ## Handoff

    - All code is done and committed on `offline`, not pushed.
    - Read first: `sync/merge.example`, `sync/send.example`.
    - Trap: a failed batch stays in the table and is sent again.
    """#

    /// The user changed their mind, so the first option is now the one ruled out.
    static let trailSharing = #"""
    # Share a trail

    > Hikers want to send a route to a friend who doesn't have the app.

    ## Approach

    How does the friend open it?

    | | Send a file | Send a link | Show a code |
    |---|---|---|---|
    | Friend sees | A file to import | The map in a browser | A code to scan |
    | Works from afar | Yes | Yes | No |
    | Verdict | ❌ Replaced by the link | Your pick | ❌ Not picked |

    ## Steps

    - [x] Pick how it works
    - [x] Build the file export (since replaced)
    - [x] Make a link for each trail
    - [x] Draw the map in the browser
    - [!] Open a link on your own phone (you)

    ## Decisions

    - How does the friend open it? **Replace the file with a link** (you)
    - How long does a link last? **Until the hiker deletes it, or the trail is gone** (Claude)
    - Can `MapView` change? **Don't touch it** (you)

    ## Handoff

    - Leave `MapView.example` alone. The browser map draws its own lines.
    """#

    /// Options with letters, a line under the table, and names with underscores.
    static let printLetter = #"""
    # Print a letter

    > Put a finished letter on paper in one go.

    ## Approach

    What should the command make?

    | | A: Picture | B: PDF pages |
    |---|---|---|
    | You see | One long image | Pages with margins |
    | Works like | `save_picture` | `save_page` |
    | Catch | ❌ Can't be printed on two sides | Takes a second longer |

    Going with B.

    ## Steps

    - [x] Sketch two approaches
    - [x] Pick A or B
    - [x] Lay the text out in pages
    - [x] Build the `print_letter` command
    - [/] Add page numbers

    ## Decisions

    - What should the command make? **PDF pages, like `save_page`** (you)
    - What does `print_letter` call the file? **"Letter" is enough** (you)

    ## Handoff

    - The command is in `print_letter.example`, the layout in `pages.example`.
    """#
}

extension FeaturePageSamples {
    /// A plan nobody has approved yet, so no step is started.
    static let forReview = #"""
    # Offline lists

    > Lists go blank in the supermarket basement.

    ## Approach

    How should lists work offline?

    | | Save on the phone (my pick) | Keep the last copy | Full offline database |
    |---|---|---|---|
    | With no signal | Works fully | ❌ Read only | Works fully |
    | Time to build | 2 days | 3 hours | ❌ 2 weeks |

    ## Steps

    - [ ] Add a table for unsent edits
    - [ ] Save every tap to the phone first
      - [ ] Move the list screen over
    - [ ] Send edits when signal returns
    - [ ] Test with two phones in flight mode
    """#
}
