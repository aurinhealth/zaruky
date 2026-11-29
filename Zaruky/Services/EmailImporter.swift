import Foundation
import PDFKit
import SwiftData
import UIKit
import WebKit

/// Brings receipts forwarded to the user's address into the app, filled in like a scan:
/// text from the PDF (or OCR), then the same parser and folder suggestion as the form.
@MainActor
enum EmailImporter {
    struct Outcome {
        var added: [Purchase] = []
        /// Left on the server because the free version is full.
        var waiting = 0
        /// Couldn't be opened; deleted so they don't come back every time.
        var failed = 0
    }

    private static var isRunning = false

    /// - Parameter room: how many receipts still fit (nil = unlimited).
    static func run(context: ModelContext, folders: [Folder], room: Int?) async -> Outcome {
        var outcome = Outcome()
        guard InboxService.isSetUp, !DemoMode.isOn, !isRunning else { return outcome }
        isRunning = true
        defer { isRunning = false }

        guard let items = try? await InboxService.pending(), !items.isEmpty else { return outcome }
        for item in items.sorted(by: { $0.received < $1.received }) {
            if let room, outcome.added.count >= room {
                outcome.waiting += 1
                continue
            }
            guard let data = try? await InboxService.download(item) else { continue }
            guard let receipt = await receipt(from: data, type: item.type) else {
                if (try? await InboxService.remove(item)) == true { outcome.failed += 1 }
                continue
            }
            let purchase = await makePurchase(from: receipt, item: item, folders: folders)
            // Delete first: if another device already took it, don't add it twice.
            guard (try? await InboxService.remove(item)) == true else { continue }
            context.insert(purchase)
            try? context.save()
            NotificationService.schedule(for: purchase)
            outcome.added.append(purchase)
        }
        return outcome
    }

    private static func receipt(from data: Data, type: String) async -> ImportedReceipt? {
        if type == "html" {
            guard let html = String(data: data, encoding: .utf8),
                  let pdf = await HTMLToPDF.render(html) else { return nil }
            return FileImport.fromPDF(pdf)
        }
        return FileImport.load(data)
    }

    private static func makePurchase(from receipt: ImportedReceipt, item: InboxService.Item, folders: [Folder]) async -> Purchase {
        let text: String
        if let pdfText = receipt.text {
            text = pdfText
        } else {
            text = (try? await OCRService.recognizeText(in: receipt.image)) ?? ""
        }
        let draft = await ReceiptParser.parse(text)
        let subject = cleanSubject(item.subject)

        let product = draft.productName.isEmpty
            ? (subject.isEmpty ? L("Účtenka z e-mailu", "Receipt from e-mail", "Beleg aus E-Mail") : subject)
            : draft.productName
        var folder: Folder?
        if !folders.isEmpty,
           let name = await FolderSuggester.suggest(product: product, store: draft.storeName, folders: folders.map(\.name)) {
            folder = folders.first { $0.name == name }
        }
        let note = subject.isEmpty
            ? L("Přidáno z e-mailu.", "Added from e-mail.", "Aus E-Mail hinzugefügt.")
            : L("Přidáno z e-mailu „\(subject)“.", "Added from the e-mail “\(subject)”.", "Aus der E-Mail „\(subject)“ hinzugefügt.")

        let purchase = Purchase(
            productName: product,
            storeName: draft.storeName,
            purchaseDate: draft.purchaseDate ?? isoDate(item.received) ?? Date(),
            price: draft.price,
            warrantyMonths: draft.warrantyMonths ?? AppSettings.defaultWarrantyMonths,
            notes: note,
            receiptImageData: receipt.image.jpegData(compressionQuality: 0.7),
            folder: folder
        )
        purchase.currencyCode = draft.currencyCode ?? AppSettings.currency
        purchase.serialNumber = draft.serialNumber ?? ""
        return purchase
    }

    /// "Fwd: WG: Faktura 123" → "Faktura 123".
    static func cleanSubject(_ subject: String) -> String {
        var text = subject.trimmingCharacters(in: .whitespaces)
        let prefix = /^(fwd?|fw|wg|tr|rv|i|re|aw|odp|sv|vs|enc|rif|doorst)\s*:\s*/.ignoresCase()
        while let match = text.firstMatch(of: prefix) {
            text = String(text[match.range.upperBound...])
        }
        return String(text.prefix(80))
    }

    private static func isoDate(_ string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: string)
    }
}

/// Prints an e-mail body to PDF, so a receipt sent as the text of an e-mail is kept like a PDF invoice.
@MainActor
final class HTMLToPDF: NSObject, WKNavigationDelegate {
    private var continuation: CheckedContinuation<Bool, Never>?

    static func render(_ html: String) async -> PDFDocument? {
        let renderer = HTMLToPDF()
        return await renderer.run(html)
    }

    private func run(_ html: String) async -> PDFDocument? {
        let configuration = WKWebViewConfiguration()
        // E-mails don't need scripts, and they shouldn't run any.
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 640, height: 900), configuration: configuration)
        webView.navigationDelegate = self
        webView.loadHTMLString(html, baseURL: nil)

        let loaded = await withCheckedContinuation { continuation in
            self.continuation = continuation
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(15))
                self?.finish(false)
            }
        }
        guard loaded else { return nil }
        // Let pictures arrive after the page itself.
        try? await Task.sleep(for: .milliseconds(800))

        let height = (try? await webView.evaluateJavaScript("document.body.scrollHeight") as? Double) ?? 900
        let config = WKPDFConfiguration()
        // About three A4 pages at most: the receipt is at the top, the shop's footer below.
        config.rect = CGRect(x: 0, y: 0, width: 640, height: min(max(height, 300), 2700))
        guard let data = try? await webView.pdf(configuration: config) else { return nil }
        return PDFDocument(data: data)
    }

    private func finish(_ ok: Bool) {
        continuation?.resume(returning: ok)
        continuation = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finish(true)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(false)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finish(false)
    }

    /// Links in the e-mail are never followed.
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        navigationAction.navigationType == .other ? .allow : .cancel
    }
}
