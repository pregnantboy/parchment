import AppKit
import Charts
import ParchmentCore
import SwiftMath
import SwiftUI
import WebKit

/// Draws rich fenced blocks for reading mode: ```mermaid diagrams, ```latex formulas, ```csv grids
/// and ```chart charts. Like tables, each becomes a picture the styler places below the block, drawn
/// once for light and once for dark so switching appearance needs no restyle.
///
/// Mermaid runs in a hidden web view, so its pictures arrive a moment later: `render` returns `nil`
/// at first and `didRender` is posted when the picture is ready.
@MainActor
final class RichBlockRenderer {
    static let shared = RichBlockRenderer()
    static let didRender = Notification.Name("ParchmentRichBlockDidRender")

    struct Rendered {
        let image: NSImage
        let height: Double
    }

    private struct Key: Hashable {
        let kind: RichBlock.Kind
        let source: String
        let width: Int
        let fontSize: Double
    }

    private var cache: [Key: Rendered] = [:]
    private var pending: Set<Key> = []
    private static let cacheLimit = 64
    private static let scale = 2.0

    func render(_ kind: RichBlock.Kind, source: String, width: Double, fontSize: Double) -> Rendered? {
        guard width >= 40 else { return nil }
        let key = Key(kind: kind, source: source, width: Int(width.rounded(.down)), fontSize: fontSize)
        if let cached = cache[key] { return cached }
        let rendered: Rendered?
        switch kind {
        case .csv:
            rendered = renderCSV(source, width: Double(key.width), fontSize: fontSize)
        case .latex:
            rendered = renderLatex(source, width: Double(key.width), fontSize: fontSize)
        case .chart:
            rendered = renderChart(source, width: Double(key.width), fontSize: fontSize)
        case .mermaid:
            if !pending.contains(key) {
                pending.insert(key)
                MermaidRenderer.shared.render(source, width: Double(key.width)) { [weak self] light, dark, error in
                    guard let self else { return }
                    self.pending.remove(key)
                    if let light, let dark {
                        self.store(Self.pair(light: light, dark: dark), for: key)
                    } else {
                        self.store(Self.message("Couldn\u{2019}t draw this diagram: \(error ?? "unknown error")", width: Double(key.width), fontSize: fontSize), for: key)
                    }
                    NotificationCenter.default.post(name: Self.didRender, object: self)
                }
            }
            return nil
        }
        if let rendered { store(rendered, for: key) }
        return rendered
    }

    private func store(_ rendered: Rendered?, for key: Key) {
        guard let rendered else { return }
        if cache.count >= Self.cacheLimit { cache.removeAll() }
        cache[key] = rendered
    }

    // MARK: CSV

    /// A CSV grid, drawn as a Markdown table by `TableRenderer`; the first row is the header.
    private func renderCSV(_ source: String, width: Double, fontSize: Double) -> Rendered? {
        let rows = CSV.rows(source)
        guard let header = rows.first else { return nil }
        let columns = rows.map(\.count).max() ?? header.count
        func row(_ cells: [String]) -> String {
            let padded = cells + Array(repeating: "", count: max(0, columns - cells.count))
            return "| " + padded.map { $0.replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: " ") }.joined(separator: " | ") + " |"
        }
        let markdown = ([row(header), "|" + Array(repeating: " --- |", count: columns).joined()] + rows.dropFirst().map(row)).joined(separator: "\n")
        return TableRenderer.shared.render(markdown, width: width, fontSize: fontSize).map { Rendered(image: $0.image, height: $0.height) }
    }

    // MARK: LaTeX

    private func renderLatex(_ source: String, width: Double, fontSize: Double) -> Rendered? {
        let latex = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !latex.isEmpty else { return nil }
        func draw(_ color: NSColor) -> (NSImage?, String?) {
            var math = MathImage(latex: latex, fontSize: CGFloat(fontSize * 1.25), textColor: color, labelMode: .display, textAlignment: .left)
            let (error, image, _) = math.asImage()
            return (image, error?.localizedDescription)
        }
        let (light, error) = draw(Self.srgb(Palette.ink, dark: false))
        let (dark, _) = draw(Self.srgb(Palette.ink, dark: true))
        guard let light, let dark, light.size.width > 0, light.size.height > 0 else {
            return Self.message("Couldn\u{2019}t read this formula: \(error ?? "it is empty")", width: width, fontSize: fontSize)
        }
        var size = light.size
        if size.width > width {
            size = NSSize(width: width, height: size.height * width / size.width)
        }
        let image = NSImage(size: size, flipped: false) { rect in
            let isDark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            (isDark ? dark : light).draw(in: rect)
            return true
        }
        image.cacheMode = .never
        return Rendered(image: image, height: Double(size.height).rounded(.up))
    }

    // MARK: Charts

    private func renderChart(_ source: String, width: Double, fontSize: Double) -> Rendered? {
        switch ChartSpec.parse(source) {
        case .failure(let failure):
            return Self.message(failure.description, width: width, fontSize: fontSize)
        case .success(let spec):
            let height = min(320, max(180, width * 0.5))
            guard let light = Self.snapshot(ChartView(spec: spec, fontSize: fontSize), width: width, height: height, dark: false),
                  let dark = Self.snapshot(ChartView(spec: spec, fontSize: fontSize), width: width, height: height, dark: true) else { return nil }
            return Self.pair(light: light, dark: dark)
        }
    }

    // MARK: Helpers

    private static func snapshot(_ view: some View, width: Double, height: Double, dark: Bool) -> NSImage? {
        let renderer = ImageRenderer(content: view
            .frame(width: width, height: height)
            .environment(\.colorScheme, dark ? .dark : .light))
        renderer.scale = scale
        renderer.isOpaque = false
        guard let cgImage = renderer.cgImage else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: Double(cgImage.width) / scale, height: Double(cgImage.height) / scale))
    }

    /// One picture that draws `light` or `dark` to match the appearance it is drawn in.
    private static func pair(light: NSImage, dark: NSImage) -> Rendered {
        let size = light.size
        let image = NSImage(size: size, flipped: false) { rect in
            let isDark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            (isDark ? dark : light).draw(in: rect)
            return true
        }
        image.cacheMode = .never
        return Rendered(image: image, height: Double(size.height).rounded(.up))
    }

    /// A short note in muted italics, shown where a block can't be drawn.
    private static func message(_ text: String, width: Double, fontSize: Double) -> Rendered? {
        let attributed = NSAttributedString(string: text, attributes: [
            .font: FontBook.shared.text(size: max(11, fontSize - 2), italic: true),
            .foregroundColor: Palette.muted
        ])
        let bounds = attributed.boundingRect(with: NSSize(width: width, height: 400), options: [.usesLineFragmentOrigin])
        let size = NSSize(width: width, height: ceil(bounds.height) + 4)
        let image = NSImage(size: size, flipped: true) { rect in
            attributed.draw(with: NSRect(x: 0, y: 2, width: rect.width, height: rect.height - 2), options: [.usesLineFragmentOrigin])
            return true
        }
        image.cacheMode = .never
        return Rendered(image: image, height: Double(size.height))
    }

    /// `color` resolved for light or dark, since SwiftMath draws with a fixed color.
    private static func srgb(_ color: NSColor, dark: Bool) -> NSColor {
        var resolved = color
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            resolved = color.usingColorSpace(.sRGB) ?? color
        }
        return resolved
    }
}

/// A bar or line chart of a ```chart block, in Parchment's colors.
private struct ChartView: View {
    let spec: ChartSpec
    let fontSize: Double

    private static let palette: [Color] = [
        Color(nsColor: Palette.accent), Color(red: 0.24, green: 0.45, blue: 0.62),
        Color(red: 0.42, green: 0.55, blue: 0.28), Color(red: 0.62, green: 0.45, blue: 0.16),
        Color(red: 0.48, green: 0.32, blue: 0.56)
    ]

    var body: some View {
        Chart {
            ForEach(Array(spec.series.enumerated()), id: \.offset) { _, series in
                ForEach(Array(series.values.enumerated()), id: \.offset) { index, value in
                    if let value, index < spec.labels.count {
                        if spec.style == .bar {
                            BarMark(x: .value(spec.labelTitle, spec.labels[index]), y: .value(series.name, value))
                                .foregroundStyle(by: .value("Series", series.name))
                                .position(by: .value("Series", series.name))
                        } else {
                            LineMark(x: .value(spec.labelTitle, spec.labels[index]), y: .value(series.name, value))
                                .foregroundStyle(by: .value("Series", series.name))
                                .symbol(by: .value("Series", series.name))
                                .interpolationMethod(.monotone)
                        }
                    }
                }
            }
        }
        .chartForegroundStyleScale(range: Self.palette)
        .chartLegend(spec.series.count > 1 ? .visible : .hidden)
        .font(.system(size: max(10, fontSize - 3), design: .serif))
        .padding(.vertical, 6)
    }
}

/// Renders Mermaid source to pictures in a hidden web view with the bundled Mermaid script, one
/// diagram at a time.
@MainActor
private final class MermaidRenderer: NSObject, WKNavigationDelegate {
    static let shared = MermaidRenderer()

    typealias Completion = (NSImage?, NSImage?, String?) -> Void

    private var webView: WKWebView?
    private var window: NSWindow?
    private var isLoaded = false
    private var queue: [(source: String, width: Double, completion: Completion)] = []
    private var isBusy = false
    private var counter = 0

    func render(_ source: String, width: Double, completion: @escaping Completion) {
        queue.append((source, width, completion))
        startIfNeeded()
        next()
    }

    private func startIfNeeded() {
        guard webView == nil else { return }
        guard let script = Bundle.main.url(forResource: "mermaid.min", withExtension: "js") else {
            failAll("Parchment\u{2019}s copy of Mermaid is missing.")
            return
        }
        let configuration = WKWebViewConfiguration()
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        view.setValue(false, forKey: "drawsBackground")
        view.navigationDelegate = self
        // A window keeps WebKit painting, so snapshots come out; it never shows on screen.
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 800, height: 600), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.contentView = view
        self.window = window
        self.webView = view
        let html = """
        <!doctype html><html><head><meta charset="utf-8">
        <style>html,body{margin:0;padding:0;background:transparent}#out{display:inline-block}</style>
        <script src="\(script.lastPathComponent)"></script></head><body><div id="out"></div></body></html>
        """
        view.loadHTMLString(html, baseURL: script.deletingLastPathComponent())
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoaded = true
        next()
    }

    private func next() {
        guard isLoaded, !isBusy, let webView, !queue.isEmpty else { return }
        isBusy = true
        let job = queue.removeFirst()
        renderTheme("default", job.source, width: job.width, in: webView) { [weak self] light, error in
            guard let self else { return }
            guard let light else {
                job.completion(nil, nil, error)
                self.finishJob()
                return
            }
            self.renderTheme("dark", job.source, width: job.width, in: webView) { dark, error in
                job.completion(light, dark, error)
                self.finishJob()
            }
        }
    }

    private func finishJob() {
        isBusy = false
        next()
    }

    private func renderTheme(_ theme: String, _ source: String, width: Double, in webView: WKWebView, completion: @escaping (NSImage?, String?) -> Void) {
        counter += 1
        webView.frame.size.width = width
        window?.setContentSize(NSSize(width: width, height: webView.frame.height))
        let script = """
        mermaid.initialize({ startOnLoad: false, theme: theme, securityLevel: 'strict', fontFamily: 'Iowan Old Style, Georgia, serif' });
        const out = document.getElementById('out');
        out.innerHTML = '';
        const { svg } = await mermaid.render(id, source);
        out.innerHTML = svg;
        const element = out.querySelector('svg');
        element.style.maxWidth = width + 'px';
        const box = element.getBoundingClientRect();
        return [Math.ceil(box.width), Math.ceil(box.height)];
        """
        webView.callAsyncJavaScript(
            script,
            arguments: ["theme": theme, "id": "parchment-diagram-\(counter)", "source": source, "width": width],
            in: nil,
            in: .page
        ) { [weak self, weak webView] result in
            guard let self, let webView else { return }
            switch result {
            case .failure(let error):
                completion(nil, Self.message(of: error))
            case .success(let value):
                guard let size = value as? [Double], size.count == 2, size[0] > 0, size[1] > 0 else {
                    completion(nil, "Mermaid drew nothing.")
                    return
                }
                let rect = NSRect(x: 0, y: 0, width: min(size[0], width), height: size[1])
                webView.frame.size.height = max(webView.frame.height, rect.height)
                self.window?.setContentSize(webView.frame.size)
                let configuration = WKSnapshotConfiguration()
                configuration.rect = rect
                webView.takeSnapshot(with: configuration) { image, error in
                    completion(image, error.map(Self.message(of:)))
                }
            }
        }
    }

    private func failAll(_ message: String) {
        let jobs = queue
        queue = []
        for job in jobs {
            job.completion(nil, nil, message)
        }
    }

    private static func message(of error: any Error) -> String {
        let nsError = error as NSError
        if let message = nsError.userInfo["WKJavaScriptExceptionMessage"] as? String {
            return message
        }
        return error.localizedDescription
    }
}
