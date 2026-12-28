import AppKit
import SwiftUI

/// Turns while Claude is at work, wherever a plan shows that. Core Animation moves it, so the app
/// itself does nothing between frames, and a hidden window costs nothing.
struct WorkingRing: View {
    var lineWidth = 2.5

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        MotionView(isMoving: !reduceMotion) { RingMotion(lineWidth: lineWidth) }
            .background {
                Circle()
                    .strokeBorder(Color.softLine, lineWidth: lineWidth)
            }
            .accessibilityHidden(true)
    }
}

/// Light that runs along the bar of the step under way: white over the filled part, coral over the rest.
struct WorkingGlint: View {
    /// 0...1
    let fill: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !reduceMotion {
            MotionView(isMoving: true) { GlintMotion(fill: fill) }
                .id(fill)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
    }
}

/// A layer that can be fitted to its view, and set moving.
private protocol Motion: AnyObject {
    var layer: CALayer { get }
    func fit()
    func move()
    func rest()
}

private struct MotionView<M: Motion>: NSViewRepresentable {
    let isMoving: Bool
    let motion: () -> M

    func makeNSView(context: Context) -> MotionNSView {
        MotionNSView(motion())
    }

    func updateNSView(_ view: MotionNSView, context: Context) {
        view.isMoving = isMoving
    }
}

private final class MotionNSView: NSView {
    private let motion: any Motion

    var isMoving = false {
        didSet { if isMoving != oldValue { update() } }
    }

    init(_ motion: any Motion) {
        self.motion = motion
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(motion.layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Clicks go to what is under it.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        motion.layer.frame = bounds
        motion.fit()
        CATransaction.commit()
        update()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        update()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        // Only the ring's line is drawn. Gradients have no pixels of their own.
        motion.layer.mask?.contentsScale = window?.backingScaleFactor ?? 2
    }

    private func update() {
        guard window != nil, !bounds.isEmpty else { return }
        if isMoving { motion.move() } else { motion.rest() }
    }
}

extension CAAnimation {
    /// Repeats for good, in step with every other one of the same length on the screen.
    fileprivate func forever(_ duration: Double, in layer: CALayer) {
        self.duration = duration
        repeatCount = .infinity
        isRemovedOnCompletion = false
        // Thirty frames a second look the same at this size, for half the work.
        preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
        let now = layer.convertTime(CACurrentMediaTime(), from: nil)
        beginTime = now - now.truncatingRemainder(dividingBy: duration)
    }
}

private enum Coral {
    static let light = CGColor(srgbRed: 1, green: 0x7F / 255, blue: 0x5E / 255, alpha: 1)
    static let deep = CGColor(srgbRed: 0xF2 / 255, green: 0x54 / 255, blue: 0x2E / 255, alpha: 1)
}

/// A coral dot that rolls round with a fading tail. The same dot at rest means that Claude needs the user.
private final class RingMotion: Motion {
    private static let key = "turn"
    let layer = CALayer()
    private let lineWidth: Double
    private let tail = CAGradientLayer()
    private let arc = CAShapeLayer()
    private let dot = CALayer()

    init(lineWidth: Double) {
        self.lineWidth = lineWidth
        tail.type = .conic
        tail.startPoint = CGPoint(x: 0.5, y: 0.5)
        tail.endPoint = CGPoint(x: 0.5, y: 1)
        // A conic gradient runs the other way round than the dot does.
        tail.setAffineTransform(CGAffineTransform(scaleX: -1, y: 1))
        tail.colors = [Coral.deep.copy(alpha: 0)!, Coral.deep.copy(alpha: 0)!, Coral.deep]
        tail.locations = [0, 0.3, 1]
        arc.fillColor = nil
        arc.strokeColor = CGColor(gray: 0, alpha: 1)
        arc.lineWidth = lineWidth
        tail.mask = arc
        dot.backgroundColor = Coral.light
        layer.addSublayer(tail)
        layer.addSublayer(dot)
    }

    func fit() {
        let bounds = layer.bounds
        // Not its frame, which has no meaning once a layer is mirrored.
        tail.bounds = bounds
        tail.position = CGPoint(x: bounds.midX, y: bounds.midY)
        arc.frame = bounds
        arc.path = CGPath(ellipseIn: bounds.insetBy(dx: lineWidth / 2, dy: lineWidth / 2), transform: nil)
        let size = lineWidth + 1.5
        dot.frame = CGRect(x: bounds.midX - size / 2, y: bounds.maxY - (lineWidth + size) / 2, width: size, height: size)
        dot.cornerRadius = size / 2
    }

    func move() {
        guard layer.animation(forKey: Self.key) == nil else { return }
        let turn = CABasicAnimation(keyPath: "transform.rotation.z")
        turn.fromValue = 0
        turn.toValue = -2 * Double.pi
        turn.forever(1.6, in: layer)
        layer.add(turn, forKey: Self.key)
    }

    func rest() { layer.removeAnimation(forKey: Self.key) }
}

/// Light over the bar, cut off at the end of its filled part, with coral under it for the rest.
private final class GlintMotion: Motion {
    private static let key = "run"
    let layer = CALayer()
    private let fill: Double
    private let filled = CALayer()
    private let coral = GlintMotion.band(Coral.deep, 0.5)
    private let white = GlintMotion.band(CGColor(gray: 1, alpha: 1), 0.6)

    init(fill: Double) {
        self.fill = fill
        layer.masksToBounds = true
        filled.masksToBounds = true
        layer.addSublayer(coral)
        layer.addSublayer(filled)
        filled.addSublayer(white)
    }

    private static func band(_ color: CGColor, _ alpha: Double) -> CAGradientLayer {
        let band = CAGradientLayer()
        band.startPoint = CGPoint(x: 0, y: 0.5)
        band.endPoint = CGPoint(x: 1, y: 0.5)
        band.colors = [color.copy(alpha: 0)!, color.copy(alpha: alpha)!, color.copy(alpha: 0)!]
        return band
    }

    private var width: Double { max(layer.bounds.width * 0.45, 24) }

    func fit() {
        let size = layer.bounds.size
        layer.cornerRadius = size.height / 2
        filled.frame = CGRect(x: 0, y: 0, width: max(size.height, size.width * fill), height: size.height)
        filled.cornerRadius = size.height / 2
        for band in [coral, white] {
            band.frame = CGRect(x: -width, y: 0, width: width, height: size.height)
        }
        // How far they run changed with the width.
        rest()
    }

    func move() {
        for band in [coral, white] where band.animation(forKey: Self.key) == nil {
            let run = CAKeyframeAnimation(keyPath: "position.x")
            let start = -width / 2, end = layer.bounds.width + width / 2
            // A breath between two runs.
            run.values = [start, end, end]
            run.keyTimes = [0, 0.7, 1]
            run.timingFunctions = [CAMediaTimingFunction(name: .easeInEaseOut), CAMediaTimingFunction(name: .linear)]
            run.forever(2.4, in: band)
            band.add(run, forKey: Self.key)
        }
    }

    func rest() {
        for band in [coral, white] { band.removeAnimation(forKey: Self.key) }
    }
}
