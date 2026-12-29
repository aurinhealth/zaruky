import SwiftUI

/// Asks about reminders after the first saved receipt, showing the notification that will come.
/// iOS shows its own prompt only once, so it follows only when the user agrees here.
struct ReminderPromptView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Receipt used in the sample notification; nil when none has a reminder ahead of it.
    let purchase: Purchase?
    var onAllow: () async -> Void
    var onDecline: () -> Void

    @State private var showBanner = false
    @State private var isAsking = false

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                phone
                VStack(spacing: 8) {
                    Text(L("Připomenout konec záruky?", "Remind you before the warranty ends?", "Vor Garantieende erinnern?"))
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text(L("Ozvu se \(AppFormat.days(AppSettings.reminderDays)) předtím, než záruka skončí, ať stihneš případnou reklamaci.", "You'll hear from me \(AppFormat.days(AppSettings.reminderDays)) before a warranty ends, so there's time for a claim.", "Ich melde mich \(AppFormat.days(AppSettings.reminderDays)) vor Garantieende, damit noch Zeit für eine Reklamation ist."))
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 24)
            .padding(.top, 32)
            .padding(.bottom, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaBar(edge: .bottom) { buttons }
        .presentationDetents([.fraction(0.72), .large])
        // Solid: the green scan button underneath would show through behind "Not now".
        .presentationBackground(Color(.systemBackground))
        // An answer is needed, as with the system prompt that follows.
        .interactiveDismissDisabled()
        .task {
            guard !reduceMotion else { return showBanner = true }
            try? await Task.sleep(for: .milliseconds(500))
            withAnimation(.spring(duration: 0.6, bounce: 0.25)) { showBanner = true }
        }
    }

    private var buttons: some View {
        VStack(spacing: 10) {
            Button {
                isAsking = true
                Task {
                    await onAllow()
                    dismiss()
                }
            } label: {
                Text(L("Připomínat", "Remind me", "Erinnern"))
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .tint(Theme.brandFill)
            .controlSize(.large)

            Button {
                onDecline()
                dismiss()
            } label: {
                Text(L("Teď ne", "Not now", "Jetzt nicht"))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .disabled(isAsking)
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
    }

    /// Top of a locked iPhone at nine in the morning, when reminders arrive.
    private var phone: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 40, topTrailingRadius: 40, style: .continuous)
        return VStack(spacing: 14) {
            Text(nineOClock, format: .dateTime.hour().minute())
                .font(.system(size: 52, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .accessibilityHidden(true)
            banner
                .opacity(showBanner ? 1 : 0)
                .offset(y: showBanner ? 0 : -36)
                .scaleEffect(showBanner ? 1 : 0.94)
        }
        .padding(.horizontal, 14)
        .padding(.top, 26)
        .padding(.bottom, 44)
        .frame(maxWidth: .infinity)
        .background {
            LinearGradient(colors: [Color(red: 0.06, green: 0.50, blue: 0.37), Color(red: 0.02, green: 0.28, blue: 0.21)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(Color.primary.opacity(0.85), lineWidth: 5) }
        // Fades out below the notification, which stays readable at any text size.
        .mask {
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 44)
            }
        }
    }

    private var banner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 20))
                .symbolRenderingMode(.palette)
                .foregroundStyle(Color(red: 0.03, green: 0.36, blue: 0.26), Theme.amber)
                .frame(width: 38, height: 38)
                .background(LinearGradient(colors: [Color(red: 0.13, green: 0.70, blue: 0.50), Color(red: 0.03, green: 0.42, blue: 0.31)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: .rect(cornerRadius: 9, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(NotificationService.title)
                    .font(.subheadline.weight(.semibold))
                    .accessibilityLabel(L("Ukázka oznámení", "Sample notification", "Beispielmitteilung") + ": " + NotificationService.title)
                Text(NotificationService.body(product: purchase?.productName ?? "", end: purchase?.warrantyEndDate ?? sampleEnd))
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.black)
        .padding(12)
        .background(.white.opacity(0.92), in: .rect(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var nineOClock: Date {
        Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date()) ?? Date()
    }

    private var sampleEnd: Date {
        Calendar.current.date(byAdding: .day, value: AppSettings.reminderDays, to: Date()) ?? Date()
    }
}
