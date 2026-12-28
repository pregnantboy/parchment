import SwiftUI

/// The look of the Plans window: one material shaped by light. Raised means it can be pressed or
/// was picked, sunk means it holds something or rules an option out, and coral is the only color.
extension Color {
    static var softSurface: Color { Color(light: 0xE8EAEF, dark: 0x23262D) }
    static var softInk: Color { Color(light: 0x20232A, dark: 0xF3F4F6) }
    static var softSecondary: Color { Color(light: 0x565B67, dark: 0xA9ADB8) }
    static var softFaint: Color { Color(light: 0x8B909C, dark: 0x6D727E) }
    static var softHover: Color { Color(light: 0x1E2332, lightAlpha: 0.05, dark: 0xFFFFFF, darkAlpha: 0.045) }
    static var softLine: Color { Color(light: 0x1E2332, lightAlpha: 0.09, dark: 0xFFFFFF, darkAlpha: 0.07) }
    /// Coral dark enough (or light enough) to read as text on the surface.
    static var softAccent: Color { Color(light: 0xB13A15, dark: 0xFF8A64) }
    /// What fills a bar that isn't the picked option's.
    static var softFill: Color { Color(light: 0x9AA0AD, dark: 0x5A5F6B) }

    fileprivate static var softShade: Color { Color(light: 0xC3C8D3, dark: 0x15171B) }
    fileprivate static var softLight: Color { Color(light: 0xFFFFFF, dark: 0x30343E) }
    fileprivate static var softEdge: Color { Color(light: 0xFFFFFF, lightAlpha: 0.8, dark: 0xFFFFFF, darkAlpha: 0.06) }
}

extension LinearGradient {
    /// For fills and badges, under white marks no smaller than a check.
    static var softCoral: LinearGradient { vertical(0xFF8660, 0xEC5F38) }
    /// Darker, for white words.
    static var softCoralButton: LinearGradient { vertical(0xD3522B, 0xC94821) }

    private static func vertical(_ top: UInt32, _ bottom: UInt32) -> LinearGradient {
        LinearGradient(
            colors: [top, bottom].map { Color(light: $0, dark: $0) },
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

enum SoftDepth {
    /// Panels and the picked option.
    case raised
    /// Buttons, tiles and the selected line.
    case raisedLow
    /// Trays, fields and ruled-out cells.
    case sunk
    /// Small round marks and bars.
    case sunkLow
}

struct SoftFill<S: InsettableShape>: View {
    let depth: SoftDepth
    let shape: S

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        shape
            .fill(style)
            .overlay {
                if depth == .raised || depth == .raisedLow {
                    shape.strokeBorder(
                        LinearGradient(colors: [.softEdge, .clear], startPoint: .top, endPoint: .center),
                        lineWidth: 1
                    )
                }
            }
            .overlay {
                // Too small for their shadows to draw the edge.
                if depth == .sunkLow {
                    shape.strokeBorder(Color.softLine, lineWidth: 1)
                }
            }
            .overlay {
                // Shadows alone are too faint for Increase Contrast.
                if contrast == .increased {
                    shape.strokeBorder(Color.softSecondary, lineWidth: 1)
                }
            }
            .accessibilityHidden(true)
    }

    private var style: AnyShapeStyle {
        let surface = Color.softSurface
        return switch depth {
        case .raised:
            AnyShapeStyle(surface
                .shadow(.drop(color: .softShade, radius: 8, x: 6, y: 7))
                .shadow(.drop(color: .softLight, radius: 6.5, x: -5, y: -5)))
        case .raisedLow:
            AnyShapeStyle(surface
                .shadow(.drop(color: .softShade, radius: 4.5, x: 3, y: 4))
                .shadow(.drop(color: .softLight, radius: 3.5, x: -3, y: -3)))
        case .sunk:
            AnyShapeStyle(surface
                .shadow(.inner(color: .softShade, radius: 4, x: 3, y: 4))
                .shadow(.inner(color: .softLight, radius: 3, x: -2, y: -3)))
        case .sunkLow:
            AnyShapeStyle(surface
                .shadow(.inner(color: .softShade, radius: 2, x: 2, y: 2))
                .shadow(.inner(color: .softLight, radius: 1.5, x: -1, y: -1)))
        }
    }
}

extension View {
    func soft<S: InsettableShape>(_ depth: SoftDepth, in shape: S) -> some View {
        background { SoftFill(depth: depth, shape: shape) }
    }

    /// The small gray label above a group in the list, or above a step.
    func softLabel() -> some View {
        font(.system(size: 12, weight: .medium))
            .foregroundStyle(Color.softSecondary)
    }

    /// A surface that reaches past the text around it, so the text on it keeps the page's left edge.
    func softBleed(_ depth: SoftDepth, vertical: Double) -> some View {
        padding(.vertical, vertical)
            .padding(.horizontal, PlanLayout.bleed)
            .soft(depth, in: .rect(cornerRadius: 18))
            .padding(.horizontal, -PlanLayout.bleed)
    }
}

/// The few measures every part of the window shares. A page has two left edges: `0` for titles
/// and marks, and `textInset` for the words beside a mark.
enum PlanLayout {
    static let column = 760.0
    static let sidePadding = 36.0
    /// How far raised surfaces reach past the column.
    static let bleed = 20.0
    static let mark = 24.0
    static let textInset = 36.0
    /// The bar with the window's own buttons in it, and the line they all sit on.
    static let barHeight = 60.0
    static let windowButtonsLeading = 26.0
    static let windowButtonsWidth = 60.0
    static let panelInset = 10.0
    static let halfGap = 24.0

    static func half(of width: Double) -> Double { max((width - halfGap) / 2, 0) }
}

struct SoftButtonStyle: ButtonStyle {
    var isProminent = false
    var height = 28.0
    /// Icon buttons bring their own width.
    var sidePadding = 13.0

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .lineLimit(1)
            .foregroundStyle(labelColor)
            .padding(.horizontal, sidePadding)
            .frame(minWidth: height, minHeight: height)
            .background {
                if isProminent && isEnabled {
                    Capsule()
                        .fill(LinearGradient.softCoralButton)
                        .brightness(configuration.isPressed ? -0.06 : 0)
                } else {
                    SoftFill(depth: configuration.isPressed || !isEnabled ? .sunkLow : .raisedLow, shape: Capsule())
                }
            }
            .contentShape(.capsule)
    }

    private var labelColor: Color {
        if !isEnabled { return .softFaint }
        return isProminent ? .white : .softInk
    }
}

/// Icons without a surface of their own until the pointer is on them.
struct SoftIconStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        SoftIcon(isPressed: configuration.isPressed) { configuration.label }
    }

    private struct SoftIcon<Label: View>: View {
        let isPressed: Bool
        @ViewBuilder let label: Label
        @State private var isHovering = false

        var body: some View {
            label
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(isHovering ? Color.softInk : Color.softSecondary)
                .frame(width: 32, height: 32)
                .background {
                    if isHovering || isPressed {
                        RoundedRectangle(cornerRadius: 10).fill(Color.softHover)
                    }
                }
                .contentShape(.rect)
                .onHover { isHovering = $0 }
        }
    }
}

/// A sunk track filled from the left.
struct SoftBar: View {
    /// 0...1
    let fill: Double
    var isAccented = false
    var height = 14.0

    var body: some View {
        SoftFill(depth: .sunkLow, shape: Capsule())
            .overlay(alignment: .leading) {
                GeometryReader { geometry in
                    if fill > 0 {
                        Capsule()
                            .fill(isAccented ? AnyShapeStyle(LinearGradient.softCoral) : AnyShapeStyle(Color.softFill))
                            // Never narrower than a dot, so the shortest still shows.
                            .frame(width: max(height, geometry.size.width * min(fill, 1)))
                    }
                }
            }
            .frame(height: height)
            .accessibilityHidden(true)
    }
}

extension Color {
    /// Resolves again whenever the window turns light or dark.
    fileprivate nonisolated init(light: UInt32, lightAlpha: Double = 1, dark: UInt32, darkAlpha: Double = 1) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return .hex(isDark ? dark : light, alpha: isDark ? darkAlpha : lightAlpha)
        })
    }
}

extension NSColor {
    fileprivate nonisolated static func hex(_ hex: UInt32, alpha: Double) -> NSColor {
        NSColor(
            srgbRed: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}
