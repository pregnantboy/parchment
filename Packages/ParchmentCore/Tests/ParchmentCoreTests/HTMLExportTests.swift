import Testing
@testable import ParchmentCore

@Suite("HTML export")
struct HTMLExportTests {
    private func html(_ markdown: String) -> String {
        HTMLExport.body(of: MarkdownText(markdown))
    }

    @Test func headingsParagraphsAndInlineStyles() {
        #expect(html("# Title\n\nSome **bold** and _italic_ with `code`,\nwrapped.") ==
            "<h1>Title</h1>\n<p>Some <strong>bold</strong> and <em>italic</em> with <code>code</code>,\nwrapped.</p>\n")
    }

    @Test func linksAndEscaping() {
        #expect(html("See [docs](https://x.com/a?b=1&c=2) <now> & ~~old~~") ==
            "<p>See <a href=\"https://x.com/a?b=1&amp;c=2\">docs</a> &lt;now&gt; &amp; <del>old</del></p>\n")
    }

    @Test func nestedListsAndTasks() {
        let result = html("- one\n  - inner\n- two\n\n1. first\n2. second\n\n- [x] done\n- [/] going\n- [!] stuck")
        #expect(result == """
        <ul>
        <li>one<ul>
        <li>inner</li>
        </ul>
        </li>
        <li>two</li>
        </ul>
        <ol>
        <li>first</li>
        <li>second</li>
        </ol>
        <ul>
        <li class="task task-done"><input type="checkbox" disabled checked> done</li>
        <li class="task task-in-progress"><input type="checkbox" disabled> going</li>
        <li class="task task-blocked"><input type="checkbox" disabled> stuck</li>
        </ul>

        """)
    }

    @Test func quotesCodeRulesAndImages() {
        #expect(html("> quoted\n\n```swift\nlet a = 1 < 2\n```\n\n---\n\n![Map](map.png)") == """
        <blockquote>
        <p>quoted</p>
        </blockquote>
        <pre><code class="language-swift">let a = 1 &lt; 2</code></pre>
        <hr>
        <p><img src="map.png" alt="Map"></p>

        """)
    }

    @Test func tablesAndCSV() {
        #expect(html("| A | B |\n|---|---|\n| **1** | 2 |") ==
            "<table>\n<thead><tr><th>A</th><th>B</th></tr></thead>\n<tbody>\n<tr><td><strong>1</strong></td><td>2</td></tr>\n</tbody>\n</table>\n")
        #expect(html("```csv\nx,y\n1,2\n```") ==
            "<table>\n<thead><tr><th>x</th><th>y</th></tr></thead>\n<tbody>\n<tr><td>1</td><td>2</td></tr>\n</tbody>\n</table>\n")
        #expect(html("```mermaid\ngraph TD\nA-->B\n```") == "<pre class=\"mermaid\">graph TD\nA--&gt;B</pre>\n")
    }
}
