import SwiftUI

/// First-run picture that shows what the app does: a receipt is scanned and becomes a card
/// with its warranty. Loops quietly; with Reduce Motion it stays on the finished card.
struct WelcomeHero: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Phase: CaseIterable {
        case receipt, scanStart, scanEnd, card
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(Theme.brand.opacity(0.10))
                .frame(width: 180, height: 180)
            if reduceMotion {
                scene(.card)
            } else {
                PhaseAnimator(Phase.allCases) { phase in
                    scene(phase)
                } animation: { phase in
                    switch phase {
                    // The finished card stays for a while before the next receipt.
                    case .receipt: .easeInOut(duration: 0.5).delay(2.2)
                    case .scanStart: .easeOut(duration: 0.35).delay(0.7)
                    case .scanEnd: .easeInOut(duration: 1.2)
                    case .card: .spring(duration: 0.6, bounce: 0.3).delay(0.15)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 190)
        .accessibilityHidden(true)
    }

    private func scene(_ phase: Phase) -> some View {
        ZStack {
            receipt(isRead: phase == .scanEnd || phase == .card)
                .overlay(alignment: .top) {
                    Capsule()
                        .fill(Theme.brand)
                        .frame(width: 124, height: 3)
                        .shadow(color: Theme.brand.opacity(0.6), radius: 6)
                        .offset(y: phase == .scanEnd || phase == .card ? 118 : 4)
                        .opacity(phase == .scanStart || phase == .scanEnd ? 1 : 0)
                }
                .rotationEffect(.degrees(phase == .receipt ? -7 : 0))
                .scaleEffect(phase == .card ? 0.6 : 1)
                .opacity(phase == .card ? 0 : 1)
            card
                .scaleEffect(phase == .card ? 1 : 0.7)
                .opacity(phase == .card ? 1 : 0)
        }
    }

    private func receipt(isRead: Bool) -> some View {
        let line = isRead ? Theme.brand.opacity(0.45) : Color(.tertiarySystemFill)
        return RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(Color(.secondarySystemGroupedBackground))
            .frame(width: 96, height: 124)
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 8) {
                    Capsule().fill(line).frame(width: 46, height: 8)
                    Capsule().fill(line).frame(width: 64, height: 6)
                    Capsule().fill(line).frame(width: 54, height: 6)
                    Capsule().fill(line).frame(width: 60, height: 6)
                    Capsule().fill(Theme.brand.opacity(0.7)).frame(width: 36, height: 8).padding(.top, 6)
                }
                .padding(16)
            }
            .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
    }

    /// The same shape as a card in the list, without words.
    private var card: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "headphones")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Theme.brand)
                    .frame(width: 42, height: 42)
                    .background(Theme.brand.opacity(0.14), in: .rect(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 8) {
                    Capsule().fill(Color(.systemFill)).frame(width: 92, height: 9)
                    Capsule().fill(Color(.tertiarySystemFill)).frame(width: 62, height: 7)
                }
                Spacer(minLength: 0)
            }
            Capsule()
                .fill(Theme.brand.opacity(0.14))
                .frame(height: 6)
                .overlay(alignment: .leading) {
                    Capsule().fill(Theme.brand.gradient).frame(width: 168, height: 6)
                }
        }
        .padding(14)
        .frame(width: 236)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
        .overlay(alignment: .topTrailing) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 42))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, Theme.amber)
                .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
                .offset(x: 12, y: -16)
        }
    }
}
