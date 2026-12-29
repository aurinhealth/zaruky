import SwiftUI
import SwiftData

struct PurchaseFormView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// nil = new purchase
    let purchase: Purchase?
    let image: UIImage?
    /// Folder preselected for a new purchase (the folder the list is showing).
    var initialFolder: Folder? = nil
    /// Text already taken from a PDF; when present, OCR is skipped.
    var prefilledText: String? = nil
    /// Shown when more imported receipts wait after this one.
    var queueNote: String? = nil
    /// Called with the ID of a new purchase just before it's stored.
    var onAdd: (UUID) -> Void = { _ in }

    @Query(sort: \Folder.createdAt) private var folderQuery: [Folder]

    @State private var productName = ""
    @State private var storeName = ""
    @State private var purchaseDate = Date()
    @State private var priceText = ""
    @State private var warrantyMonths = AppSettings.defaultWarrantyMonths
    @State private var currencyCode = AppSettings.currency
    @State private var notes = ""
    @State private var serialNumber = ""
    @State private var folder: Folder?
    /// Saving waits until the receipt is read and its details are filled in, so none is lost.
    @State private var isReading = false
    @State private var readNote: String?
    @State private var didLoad = false
    @State private var saveFailed = false
    /// The field that was just filled in from the receipt.
    @State private var filledField: FilledField?

    private enum FilledField { case product, store, date, price, serial, warranty }

    private let warrantyOptions = AppSettings.warrantyOptions

    var body: some View {
        NavigationStack {
            Form {
                if let image {
                    Section {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(height: 200)
                            .frame(maxWidth: .infinity)
                            .overlay {
                                if isReading && !reduceMotion {
                                    ScanSweep().transition(.opacity)
                                }
                            }
                            .clipShape(.rect(cornerRadius: 14, style: .continuous))
                            .overlay(alignment: .bottomLeading) {
                                if isReading {
                                    HStack(spacing: 8) {
                                        ProgressView()
                                        Text(L("Čtu účtenku…", "Reading the receipt…", "Beleg wird gelesen…"))
                                            .font(.subheadline.weight(.semibold))
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                                    .glassEffect(.regular, in: .capsule)
                                    .padding(10)
                                    .transition(.opacity)
                                }
                            }
                            .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                        if let readNote, !isReading {
                            Label(readNote, systemImage: "wand.and.sparkles")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        if let queueNote {
                            Label(queueNote, systemImage: "tray.full")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .animation(.snappy, value: isReading)
                }

                Section(L("Nákup", "Purchase", "Kauf")) {
                    // Labels stay visible once a field is filled, so a filled form still says what's what.
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Produkt", "Product", "Produkt"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField(L("Co jsi koupil? (např. iPhone 16)", "What did you buy? (e.g. iPhone 16)", "Was hast du gekauft? (z. B. iPhone 16)"), text: $productName)
                            .font(.headline)
                    }
                    .listRowBackground(rowBackground(.product))
                    LabeledContent(L("Obchod", "Store", "Geschäft")) {
                        TextField(L("Obchod", "Store", "Geschäft"), text: $storeName, prompt: Text(L("např. Alza.cz", "e.g. Amazon", "z. B. Amazon")))
                            .multilineTextAlignment(.trailing)
                    }
                    .listRowBackground(rowBackground(.store))
                    DatePicker(L("Datum nákupu", "Purchase date", "Kaufdatum"), selection: $purchaseDate, in: ...Date(), displayedComponents: .date)
                        .listRowBackground(rowBackground(.date))
                    LabeledContent(L("Cena", "Price", "Preis")) {
                        HStack(spacing: 6) {
                            TextField(L("Cena", "Price", "Preis"), text: $priceText, prompt: Text("0"))
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                            Text(AppSettings.symbol(for: currencyCode)).foregroundStyle(.secondary)
                        }
                    }
                    .listRowBackground(rowBackground(.price))
                    NavigationLink {
                        CurrencyPicker(selection: $currencyCode)
                    } label: {
                        LabeledContent(L("Měna", "Currency", "Währung"), value: AppSettings.name(for: currencyCode))
                    }
                    LabeledContent(L("Sériové číslo", "Serial number", "Seriennummer")) {
                        TextField(L("Sériové číslo / IMEI", "Serial number / IMEI", "Seriennummer / IMEI"), text: $serialNumber,
                                  prompt: Text(L("nebo IMEI", "or IMEI", "oder IMEI")))
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .font(.body.monospaced())
                            .multilineTextAlignment(.trailing)
                    }
                    .listRowBackground(rowBackground(.serial))
                }

                Section {
                    Picker(L("Délka záruky", "Warranty length", "Garantiedauer"), selection: $warrantyMonths) {
                        ForEach(pickerOptions, id: \.self) { months in
                            Text(AppFormat.warrantyLength(months: months)).tag(months)
                        }
                    }
                    .listRowBackground(rowBackground(.warranty))
                    // Any other length, a month at a time.
                    Stepper(value: $warrantyMonths, in: 1...120) {
                        Text(L("Upravit po měsících", "Adjust by month", "Monatsweise anpassen"))
                            .foregroundStyle(.secondary)
                    }
                    LabeledContent {
                        Text(AppFormat.date(endDate))
                            .fontWeight(.semibold)
                            .foregroundStyle(endDate < Date() ? Color.secondary : Theme.brand)
                    } label: {
                        Label(L("Konec záruky", "Warranty ends", "Garantie endet"), systemImage: "calendar.badge.checkmark")
                    }
                } header: {
                    Text(L("Záruka", "Warranty", "Garantie"))
                } footer: {
                    Text(warrantyFooter)
                }

                if !folders.isEmpty {
                    Section(L("Složka", "Folder", "Ordner")) {
                        Picker(L("Složka", "Folder", "Ordner"), selection: $folder) {
                            Text(L("Bez složky", "No folder", "Kein Ordner")).tag(Folder?.none)
                            ForEach(folders) { folder in
                                Text(folder.name).tag(Optional(folder))
                            }
                        }
                    }
                }

                Section(L("Poznámka", "Note", "Notiz")) {
                    TextField(L("Příslušenství, kde je krabice…", "Accessories, where the box is…", "Zubehör, wo der Karton ist…"), text: $notes, axis: .vertical)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(purchase == nil ? L("Nová účtenka", "New receipt", "Neuer Beleg") : L("Upravit", "Edit", "Bearbeiten"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Zrušit", "Cancel", "Abbrechen")) { dismiss() }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(L("Hotovo", "Done", "Fertig")) {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Uložit", "Save", "Sichern")) { save() }
                        .disabled(isReading || productName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .alert(L("Účtenku se nepodařilo uložit. Zkus to prosím znovu.", "The receipt couldn't be saved. Please try again.", "Der Beleg konnte nicht gesichert werden. Bitte versuch es noch einmal."),
                   isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            }
            .task {
                guard !didLoad else { return }
                didLoad = true
                loadExisting()
                // Its own task: this one is cancelled when the currency list opens over the form,
                // and the receipt would then be read without the on-device model.
                if purchase == nil, let image { Task { await read(image) } }
            }
        }
    }

    private var folders: [Folder] {
        folderQuery.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var warrantyFooter: String {
        let legal = L("V EU platí na nové zboží zákonná záruka 24 měsíců.", "In the EU, new goods have a 24-month legal warranty.", "In der EU gilt für neue Ware eine gesetzliche Gewährleistung von 24 Monaten.")
        guard AppSettings.remindersOn else { return legal }
        let days = AppFormat.days(AppSettings.reminderDays)
        return legal + " " + L("Připomenu se \(days) před koncem.", "I'll remind you \(days) before it ends.", "Ich erinnere dich \(days) vor dem Ende.")
    }

    private var pickerOptions: [Int] {
        warrantyOptions.contains(warrantyMonths) ? warrantyOptions : (warrantyOptions + [warrantyMonths]).sorted()
    }

    private var endDate: Date {
        Calendar.current.date(byAdding: .month, value: warrantyMonths, to: purchaseDate) ?? purchaseDate
    }

    private func loadExisting() {
        guard let purchase else {
            folder = initialFolder
            return
        }
        folder = purchase.folder
        productName = purchase.productName
        storeName = purchase.storeName
        purchaseDate = purchase.purchaseDate
        priceText = purchase.price.map(Self.priceText) ?? ""
        warrantyMonths = purchase.warrantyMonths
        currencyCode = purchase.currencyCode
        notes = purchase.notes
        serialNumber = purchase.serialNumber
    }

    private func read(_ image: UIImage) async {
        isReading = true
        defer { isReading = false }
        // Anything the user changes while the receipt is being read stays as they set it.
        let untouched = (date: purchaseDate, currency: currencyCode, months: warrantyMonths)
        let text: String
        if let prefilledText, !prefilledText.isEmpty {
            text = prefilledText
        } else {
            text = (try? await OCRService.recognizeText(in: image)) ?? ""
        }
        guard !text.isEmpty else {
            readNote = L("Text se nepodařilo přečíst, vyplň údaje ručně.", "Couldn't read the text, please fill in the details.", "Der Text war nicht lesbar, bitte trag die Angaben selbst ein.")
            return
        }
        if DemoMode.readsSlowly { try? await Task.sleep(for: .seconds(20)) }
        // The `scan` store screenshot shows what on-device AI fills in, which the simulator can't run.
        let draft = DemoMode.screen == "scan" ? DemoMode.scanDraft : await ReceiptParser.parse(text)
        await fill(from: draft, untouched: untouched)
        var suggestedFolder: String?
        if folder == nil, !folders.isEmpty {
            suggestedFolder = await FolderSuggester.suggest(product: productName, store: storeName,
                                                            folders: folders.map(\.name))
            if let suggestedFolder, folder == nil {
                folder = folders.first { $0.name == suggestedFolder }
            }
        }
        readNote = draft.usedAI
            ? L("Vyplněno pomocí AI v telefonu. Zkontroluj prosím údaje.", "Filled in by on-device AI. Please check the details.", "Von der KI auf dem Gerät ausgefüllt. Bitte prüf die Angaben.")
            : L("Vyplněno automaticky. Zkontroluj prosím údaje.", "Filled in automatically. Please check the details.", "Automatisch ausgefüllt. Bitte prüf die Angaben.")
        if draft.extendedWarranty, let months = draft.warrantyMonths, warrantyMonths == months {
            let length = AppFormat.warrantyLength(months: months)
            readNote = (readNote ?? "") + " " + L("Na účtence je prodloužená záruka, nastavil jsem \(length).", "The receipt shows an extended warranty, so it's set to \(length).", "Auf dem Beleg steht eine verlängerte Garantie, deshalb sind \(length) eingestellt.")
        }
        if let suggestedFolder {
            readNote = (readNote ?? "") + " " + L("Složku „\(suggestedFolder)“ jsem navrhl podle produktu.", "Suggested the “\(suggestedFolder)” folder from the product.", "Passend zum Produkt wurde der Ordner „\(suggestedFolder)“ vorgeschlagen.")
        }
    }

    /// Puts the details in one after another, in the order they're listed, so it's clear what was read.
    private func fill(from draft: ReceiptDraft, untouched: (date: Date, currency: String, months: Int)) async {
        if productName.isEmpty, !draft.productName.isEmpty {
            await fill(.product) { productName = draft.productName }
        }
        if storeName.isEmpty, !draft.storeName.isEmpty {
            await fill(.store) { storeName = draft.storeName }
        }
        if let date = draft.purchaseDate, purchaseDate == untouched.date {
            await fill(.date) { purchaseDate = date }
        }
        // A price typed by hand keeps its currency.
        if priceText.isEmpty, currencyCode == untouched.currency, let code = draft.currencyCode { currencyCode = code }
        // The amount on the receipt is only right in the receipt's own currency.
        let currencyFits = draft.currencyCode == nil || draft.currencyCode == currencyCode
        if priceText.isEmpty, currencyFits, let price = draft.price {
            await fill(.price) { priceText = Self.priceText(price) }
        }
        if serialNumber.isEmpty, let serial = draft.serialNumber {
            await fill(.serial) { serialNumber = serial }
        }
        if let months = draft.warrantyMonths, warrantyMonths == untouched.months {
            await fill(.warranty) { warrantyMonths = months }
        }
        withAnimation(.easeOut(duration: 0.5)) { filledField = nil }
    }

    private func fill(_ field: FilledField, _ change: () -> Void) async {
        guard !reduceMotion else { return change() }
        withAnimation(.snappy(duration: 0.25)) {
            change()
            filledField = field
        }
        try? await Task.sleep(for: .milliseconds(170))
    }

    /// The usual row colour, tinted for a moment when the row is filled in from the receipt.
    private func rowBackground(_ field: FilledField) -> some View {
        Color(.secondarySystemGroupedBackground)
            .overlay(Theme.brand.opacity(filledField == field ? 0.16 : 0))
    }

    /// "1290" for whole amounts, otherwise "1290,50" or "1290.50", the same separator as on the keyboard,
    /// which follows the phone's region, not the app's language.
    private static func priceText(_ value: Double) -> String {
        let text = value.rounded() == value ? String(format: "%.0f", value) : String(format: "%.2f", value)
        return Locale.current.decimalSeparator == "," ? text.replacingOccurrences(of: ".", with: ",") : text
    }

    private var parsedPrice: Double? { Self.price(from: priceText) }

    /// Reads typed and pasted amounts: "1290,5", "1,250", "1.250,50", "1 250.50".
    static func price(from text: String) -> Double? {
        let digits = text.filter { !$0.isWhitespace }
        let parts = digits.split(omittingEmptySubsequences: false) { $0 == "," || $0 == "." }.map(String.init)
        let separators = digits.filter { $0 == "," || $0 == "." }
        guard parts.count > 1 else { return Double(digits) }

        func isGrouped(_ groups: [String]) -> Bool {
            guard let first = groups.first, first != "0", (1...3).contains(first.count) else { return false }
            return groups.dropFirst().allSatisfy { $0.count == 3 }
        }
        // Only thousands: prices have no three-digit decimals.
        if isGrouped(parts), Set(separators).count == 1 { return Double(parts.joined()) }
        let whole = Array(parts.dropLast())
        if whole.count > 1 {
            // Thousands and a different decimal separator after them.
            guard isGrouped(whole), Set(separators.dropLast()).count == 1, separators.first != separators.last else { return nil }
        }
        return Double(whole.joined() + "." + parts[parts.count - 1])
    }

    private var cleanSerial: String {
        serialNumber.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func save() {
        let name = productName.trimmingCharacters(in: .whitespaces)
        let target: Purchase
        if let purchase {
            target = purchase
            target.productName = name
            target.storeName = storeName
            target.purchaseDate = purchaseDate
            target.price = parsedPrice
            target.warrantyMonths = warrantyMonths
            target.currencyCode = currencyCode
            target.notes = notes
            target.serialNumber = cleanSerial
            target.folder = folder
        } else {
            target = Purchase(
                productName: name,
                storeName: storeName,
                purchaseDate: purchaseDate,
                price: parsedPrice,
                warrantyMonths: warrantyMonths,
                notes: notes,
                receiptImageData: image?.jpegData(compressionQuality: 0.7),
                folder: folder
            )
            target.currencyCode = currencyCode
            target.serialNumber = cleanSerial
            onAdd(target.id)
            modelContext.insert(target)
        }
        do {
            if DemoMode.failsSave { throw CocoaError(.fileWriteUnknown) }
            try modelContext.save()
        } catch {
            // The form stays open with everything in it, so nothing has to be typed again.
            modelContext.rollback()
            saveFailed = true
            return
        }
        NotificationService.schedule(for: target)
        dismiss()
    }
}

/// A band of light that passes over the receipt while it's being read.
private struct ScanSweep: View {
    @State private var atEnd = false
    private let band: CGFloat = 80

    var body: some View {
        GeometryReader { geo in
            LinearGradient(colors: [Theme.brand.opacity(0), Theme.brand.opacity(0.45)], startPoint: .top, endPoint: .bottom)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(.white)
                        .frame(height: 2)
                        .shadow(color: Theme.brand, radius: 6)
                }
                .frame(height: band)
                .offset(y: atEnd ? geo.size.height : -band)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: false)) { atEnd = true }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
