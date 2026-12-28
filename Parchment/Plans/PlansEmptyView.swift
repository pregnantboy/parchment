import ParchmentAgent
import SwiftUI

/// What the window shows before there is a plan in it.
struct PlansEmptyView: View {
    let model: PlansModel
    private let connection = ClaudeConnection.shared

    var body: some View {
        if model.library.entries.isEmpty {
            VStack(spacing: 0) {
                EmptyPicture()
                    .padding(.bottom, 36)
                Text("No plans yet")
                    .font(.system(size: 24, weight: .bold))
                    .padding(.bottom, 8)
                Group {
                    if connection.isConnected {
                        Text("Run **/parchment:start** in Claude Code to make one.")
                            .textSelection(.enabled)
                    } else {
                        Text("Claude Code writes them, and you read them here.")
                    }
                }
                .font(.system(size: 14))
                .foregroundStyle(Color.softSecondary)
                .padding(.bottom, 24)
                HStack(spacing: 12) {
                    if !connection.isConnected {
                        Button("Connect to Claude Code") { connection.confirmConnect() }
                            .buttonStyle(SoftButtonStyle(isProminent: true, height: 36, sidePadding: 18))
                    }
                    Button("Add Sample Plans", action: model.addSamples)
                        .buttonStyle(SoftButtonStyle(height: 36, sidePadding: 18))
                        .help("Puts three made-up plans in ~/Parchment, in folders that start with Sample")
                }
                if let error = model.samplesError {
                    Text(error)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.softAccent)
                        .padding(.top, 16)
                }
            }
            .multilineTextAlignment(.center)
            .padding(EdgeInsets(top: 0, leading: 40, bottom: PlanLayout.barHeight, trailing: 40))
        } else if !model.hasPlans {
            VStack(spacing: 20) {
                Text("Every project is hidden")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.softSecondary)
                SettingsLink { Text("Choose Projects\u{2026}") }
                    .buttonStyle(SoftButtonStyle.sheet)
            }
            .padding(.bottom, PlanLayout.barHeight)
        } else {
            Text("Pick a plan")
                .font(.system(size: 14))
                .foregroundStyle(Color.softSecondary)
                .padding(.bottom, PlanLayout.barHeight)
        }
    }
}

/// A plan in miniature: the picked option lifted off the page, the others under it.
private struct EmptyPicture: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(LinearGradient.softCoral, in: .circle)
                line(78, isStrong: true)
                Spacer(minLength: 0)
                line(44, isStrong: true)
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
            .soft(.raised, in: .rect(cornerRadius: 16))
            ForEach([96.0, 62.0], id: \.self) { length in
                HStack(spacing: 12) {
                    SoftFill(depth: .sunkLow, shape: Circle())
                        .frame(width: 24, height: 24)
                    line(length)
                    Spacer(minLength: 0)
                    line(length / 2.4)
                }
                .padding(.horizontal, 16)
                .frame(height: 32)
            }
        }
        .frame(width: 264)
        .accessibilityHidden(true)
    }

    private func line(_ width: Double, isStrong: Bool = false) -> some View {
        Capsule()
            .fill(isStrong ? Color.softSecondary : Color.softFill.opacity(0.55))
            .frame(width: width, height: 7)
    }
}
