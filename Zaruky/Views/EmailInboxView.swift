import SwiftUI
import UIKit

/// The user's own address for forwarding receipts, with copy and share.
/// Opened from the + menu (as a sheet) and from Settings (pushed).
struct EmailInboxView: View {
    @Environment(\.dismiss) private var dismiss
    var inSheet = true

    @State private var address = InboxService.address
    @State private var isLoading = false
    @State private var failed = false
    @State private var copied = false
    @State private var confirmNewAddress = false

    var body: some View {
        if inSheet {
            NavigationStack {
                content.toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("Hotovo", "Done", "Fertig")) { dismiss() }
                    }
                }
            }
        } else {
            content
        }
    }

    private var content: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    Image(systemName: "envelope.badge.fill")
                        .font(.system(size: 40))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Theme.amber, Theme.brand)
                        .accessibilityHidden(true)
                    Text(L("Přeposílej účtenky e-mailem", "Forward receipts by e-mail", "Belege per E-Mail weiterleiten"))
                        .font(.title3.bold())
                        .multilineTextAlignment(.center)
                    Text(L("Faktura z e-shopu přišla do e-mailu? Přepošli ji na svou adresu níže a v appce se objeví sama, i s vyplněnými údaji.", "Got an invoice from an online shop by e-mail? Forward it to your address below and it shows up in the app, details filled in.", "Rechnung vom Onlineshop per E-Mail bekommen? Leite sie an deine Adresse unten weiter, und sie erscheint in der App, samt Angaben."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }

            Section {
                addressRow
                if let address {
                    Button {
                        UIPasteboard.general.string = address
                        copied = true
                        Task {
                            try? await Task.sleep(for: .seconds(2))
                            copied = false
                        }
                    } label: {
                        Label(copied ? L("Zkopírováno", "Copied", "Kopiert") : L("Kopírovat adresu", "Copy address", "Adresse kopieren"),
                              systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .sensoryFeedback(.success, trigger: copied) { _, new in new }
                    ShareLink(item: address) {
                        Label(L("Sdílet adresu", "Share address", "Adresse teilen"), systemImage: "square.and.arrow.up")
                    }
                }
            } header: {
                Text(L("Tvoje adresa", "Your address", "Deine Adresse"))
            } footer: {
                Text(L("Tip: ulož si ji do kontaktů jako „Účtenky“, ať ji při přeposílání nemusíš hledat.", "Tip: save it as a contact called “Receipts”, so it's easy to find when forwarding.", "Tipp: Speichere sie als Kontakt „Belege“, dann findest du sie beim Weiterleiten sofort."))
            }

            Section {
                step(1, L("Otevři e-mail s účtenkou nebo fakturou.", "Open the e-mail with the receipt or invoice.", "Öffne die E-Mail mit dem Beleg oder der Rechnung."))
                step(2, L("Klepni na Přeposlat a pošli ho na svou adresu.", "Tap Forward and send it to your address.", "Tippe auf Weiterleiten und schick sie an deine Adresse."))
                step(3, L("Při dalším otevření appky bude účtenka v seznamu.", "Next time you open the app, the receipt is in the list.", "Beim nächsten Öffnen der App ist der Beleg in der Liste."))
            } header: {
                Text(L("Jak na to", "How it works", "So geht's"))
            } footer: {
                Text(L("Funguje PDF nebo obrázek v příloze i účtenka přímo v textu e-mailu, do 20 MB. Na našem serveru e-mail čeká jen do stažení do appky, nejdéle 30 dní, a pak se smaže.", "Works with a PDF or picture attached, or a receipt in the text of the e-mail, up to 20 MB. The e-mail waits on our server only until the app downloads it, at most 30 days, then it's deleted.", "Klappt mit PDF oder Bild im Anhang oder einem Beleg im Text der E-Mail, bis 20 MB. Die E-Mail wartet auf unserem Server nur, bis die App sie lädt, höchstens 30 Tage, dann wird sie gelöscht."))
            }

            if address != nil && !DemoMode.isOn {
                Section {
                    Button(L("Získat novou adresu", "Get a new address", "Neue Adresse holen"), role: .destructive) {
                        confirmNewAddress = true
                    }
                    .disabled(isLoading)
                } footer: {
                    Text(L("Když na adresu chodí spam. Stará adresa přestane fungovat.", "If the address gets spam. The old address stops working.", "Falls an die Adresse Spam kommt. Die alte Adresse funktioniert dann nicht mehr."))
                }
            }
        }
        .navigationTitle(L("Přidávání e-mailem", "Add by e-mail", "Per E-Mail hinzufügen"))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(L("Získat novou adresu?", "Get a new address?", "Neue Adresse holen?"),
                            isPresented: $confirmNewAddress, titleVisibility: .visible) {
            Button(L("Nová adresa", "New address", "Neue Adresse"), role: .destructive) {
                Task { await load(replacing: true) }
            }
        } message: {
            Text(L("Na starou adresu už účtenky nedorazí. Ty, které tam ještě čekají, se smažou.", "Receipts sent to the old address won't arrive any more. Any still waiting there are deleted.", "An die alte Adresse geschickte Belege kommen nicht mehr an. Was dort noch wartet, wird gelöscht."))
        }
        .task { await load(replacing: false) }
    }

    @ViewBuilder
    private var addressRow: some View {
        if let address {
            Text(address)
                .font(.body.monospaced().weight(.semibold))
                .textSelection(.enabled)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.vertical, 4)
                .accessibilityLabel(address)
        } else if failed {
            VStack(alignment: .leading, spacing: 6) {
                Text(L("Adresu se nepodařilo vytvořit. Jsi online?", "Couldn't create the address. Are you online?", "Die Adresse ließ sich nicht anlegen. Bist du online?"))
                    .foregroundStyle(.secondary)
                Button(L("Zkusit znovu", "Try again", "Erneut versuchen")) { Task { await load(replacing: false) } }
            }
        } else {
            HStack(spacing: 10) {
                ProgressView()
                Text(L("Vytvářím adresu…", "Creating your address…", "Adresse wird angelegt…"))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(n)")
                .font(.subheadline.bold())
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Theme.brand.gradient, in: .circle)
            Text(text)
        }
        .accessibilityElement(children: .combine)
    }

    private func load(replacing: Bool) async {
        guard !isLoading else { return }
        isLoading = true
        failed = false
        defer { isLoading = false }
        do {
            address = replacing ? try await InboxService.replaceAddress() : try await InboxService.setUp()
        } catch {
            // The address is still shown when it exists; the server registers it on the next try.
            if address == nil { failed = true }
        }
    }
}
