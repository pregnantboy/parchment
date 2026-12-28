import SwiftUI

extension View {
    /// What every dialog of the app stands on.
    func softSheet() -> some View {
        padding(28)
            .frame(width: 440, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(Color.softInk)
            .font(.system(size: 13))
            .background(Color.softSurface)
            .presentationBackground(Color.softSurface)
    }
}

struct SheetHeading: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 20, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .foregroundStyle(Color.softSecondary)
                .lineSpacing(3)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct SheetButtons<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 12) {
            Spacer()
            content
        }
        .padding(.top, 26)
    }
}

extension SoftButtonStyle {
    static var sheet: SoftButtonStyle { SoftButtonStyle(height: 34, sidePadding: 18) }
    static var sheetProminent: SoftButtonStyle { SoftButtonStyle(isProminent: true, height: 34, sidePadding: 18) }
}
