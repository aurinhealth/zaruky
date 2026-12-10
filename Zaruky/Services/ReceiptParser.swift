import Foundation
import FoundationModels

/// Data pulled out of a receipt, used to prefill the form.
struct ReceiptDraft {
    var storeName: String = ""
    var productName: String = ""
    var purchaseDate: Date?
    var price: Double?
    /// ISO code of the currency printed on the receipt (Kč → CZK, € → EUR). nil when it doesn't say;
    /// the form then uses the default from Settings.
    var currencyCode: String?
    /// nil when the receipt doesn't say; the form then uses the default from Settings.
    var warrantyMonths: Int?
    /// The receipt shows a warranty bought on top of the legal one (e.g. Alza's "Prodloužená záruka +3 roky").
    var extendedWarranty: Bool = false
    /// "S/N: …" or "IMEI: …" printed on the receipt.
    var serialNumber: String?
    var usedAI: Bool = false
}

@Generable
struct ReceiptExtraction {
    @Guide(description: "Název obchodu nebo prodejce, např. Alza, Datart, IKEA")
    var storeName: String

    @Guide(description: "Název hlavního zakoupeného produktu, stručně, např. iPhone 16 128 GB")
    var productName: String

    @Guide(description: "Datum nákupu ve formátu RRRR-MM-DD, nebo prázdný text, pokud datum chybí")
    var purchaseDate: String

    @Guide(description: "Celková zaplacená cena jako číslo bez měny, 0 pokud není známa")
    var totalPrice: Double

    @Guide(description: "Třípísmenný kód ISO 4217 měny, ve které je cena na účtence (Kč = CZK, € = EUR, $ = USD, zł = PLN, £ = GBP). Prázdný text, pokud měna na účtence není.")
    var currencyCode: String

    @Guide(description: "Celková délka záruky v měsících, včetně prodloužené záruky koupené navíc (např. zákonných 24 měsíců + prodloužená záruka o 3 roky = 60). Pokud není na účtence uvedena, 24.")
    var warrantyMonths: Int

    @Guide(description: "true, pokud účtenka obsahuje prodlouženou nebo rozšířenou záruku (např. položka „Prodloužená záruka“, „+1 rok záruky“, „Záruka 5 let“), jinak false")
    var hasExtendedWarranty: Bool
}

enum ReceiptParser {
    static func parse(_ text: String) async -> ReceiptDraft {
        let fallback = parseWithRules(text)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return fallback }

        if case .available = SystemLanguageModel.default.availability {
            if let ai = try? await parseWithModel(text) {
                var draft = ReceiptDraft(usedAI: true)
                draft.storeName = ai.storeName.isEmpty ? fallback.storeName : ai.storeName
                draft.productName = ai.productName
                draft.purchaseDate = isoDate(ai.purchaseDate) ?? fallback.purchaseDate
                draft.price = ai.totalPrice > 0 ? ai.totalPrice : fallback.price
                // The rules count the currency marks actually printed, so they win over the model.
                draft.currencyCode = fallback.currencyCode ?? validCurrency(ai.currencyCode)
                draft.serialNumber = fallback.serialNumber
                draft.warrantyMonths = fallback.warrantyMonths
                draft.extendedWarranty = fallback.extendedWarranty
                // The rules read the receipt's own words, so they win. The model answers 24 when the
                // receipt says nothing, so its 24 doesn't count; past 24 it must say it saw an extension.
                let aiMonths = (1...240).contains(ai.warrantyMonths) ? ai.warrantyMonths : nil
                if fallback.warrantyMonths == nil, let aiMonths, aiMonths != 24 {
                    if aiMonths < 24 || ai.hasExtendedWarranty {
                        draft.warrantyMonths = aiMonths
                        draft.extendedWarranty = aiMonths > 24
                    }
                }
                return draft
            }
        }
        return fallback
    }

    private static func parseWithModel(_ text: String) async throws -> ReceiptExtraction {
        let session = LanguageModelSession(instructions: """
            Jsi asistent, který z textu účtenky (přečteného OCR, může obsahovat chyby) \
            vytáhne údaje o nákupu. Odpovídej jen údaji z účtenky, nic si nevymýšlej.
            """)
        let prompt = "Text účtenky:\n\(text.prefix(4000))"
        let response = try await session.respond(to: prompt, generating: ReceiptExtraction.self)
        return response.content
    }

    // MARK: - Rule-based fallback

    static func parseWithRules(_ text: String) -> ReceiptDraft {
        var draft = ReceiptDraft()
        let lines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        draft.storeName = lines.first ?? ""
        draft.purchaseDate = firstDate(in: text)
        draft.price = totalPrice(in: lines)
        draft.currencyCode = currency(in: text)
        draft.serialNumber = serialNumber(in: text)
        if let warranty = warranty(in: text) {
            draft.warrantyMonths = warranty.months
            draft.extendedWarranty = warranty.extended
        }
        return draft
    }

    private static func isoDate(_ string: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: string.trimmingCharacters(in: .whitespaces))
    }

    /// The first sensible date: 20.12.2024, 20/12/24, 20-12-2024 or 2024-12-20.
    /// Day comes first, except on phones set to the United States.
    private static func firstDate(in text: String) -> Date? {
        let monthFirst = Locale.current.region?.identifier == "US"
        let ns = text as NSString
        var candidates: [(location: Int, day: Int, month: Int, year: Int)] = []

        let dmy = #"(?<!\d)(\d{1,2})\s?([./-])\s?(\d{1,2})\s?\2\s?(\d{2,4})(?!\d)"#
        if let regex = try? NSRegularExpression(pattern: dmy) {
            for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                guard let a = Int(ns.substring(with: m.range(at: 1))),
                      let b = Int(ns.substring(with: m.range(at: 3))),
                      var y = Int(ns.substring(with: m.range(at: 4))) else { continue }
                if y < 100 { y += 2000 }
                // A slash date with a first number over 12 can only be day first.
                let swap = monthFirst && ns.substring(with: m.range(at: 2)) == "/" && a <= 12
                candidates.append((m.range.location, swap ? b : a, swap ? a : b, y))
            }
        }
        let iso = #"(?<!\d)(\d{4})-(\d{1,2})-(\d{1,2})(?!\d)"#
        if let regex = try? NSRegularExpression(pattern: iso) {
            for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                guard let y = Int(ns.substring(with: m.range(at: 1))),
                      let mo = Int(ns.substring(with: m.range(at: 2))),
                      let d = Int(ns.substring(with: m.range(at: 3))) else { continue }
                candidates.append((m.range.location, d, mo, y))
            }
        }

        for c in candidates.sorted(by: { $0.location < $1.location }) {
            var comps = DateComponents()
            comps.day = c.day; comps.month = c.month; comps.year = c.year
            if (1...31).contains(c.day), (1...12).contains(c.month), (2000...2100).contains(c.year),
               let date = Calendar.current.date(from: comps), date <= Date(),
               // 31.02. would roll over to 3 March: a date that doesn't exist is an OCR misread.
               Calendar.current.component(.day, from: date) == c.day,
               Calendar.current.component(.month, from: date) == c.month {
                return date
            }
        }
        return nil
    }

    private static let totalKeywords = ["celkem", "k úhradě", "k uhrade", "total", "suma", "zaplaceno",
                    "summe", "gesamt", "insgesamt", "endsumme", "rechnungssumme", "bruttosumme", "zu zahlen",
                    "celkom", "na úhradu", "na uhradu", "razem", "do zapłaty", "do zaplaty",
                    "montant", "à payer", "a payer", "importe", "a pagar", "totale", "totaal", "te betalen"]

    /// A total line that says the tax is included is the amount paid.
    private static let taxIncluded = #"(?:\bv[čc]\.|\bv[čc]etn|\bvr[áa]tane|\bincl|\binkl|\bttc\b|\bcon iva|\bz vat|\bbrutto)"#
    /// A total line before tax ("Celkem bez DPH", "Netto") or of the tax itself ("Total TVA").
    private static let taxOrNet = #"(?:\bbez\b|\bz[áa]klad|\bnetto|\bexcl|\bohne\b|\bhors\b|\bsin\b|\bsenza\b|\bsem\b|\bzonder\b|\bprzed\b|\bdph\b|\bvat\b|\btva\b|\bmwst\b|\biva\b|\bbtw\b|\btax\b|\bust\b|\bptu\b)"#
    /// A count of items ("Total items: 3"), when it is the line's only number.
    private static let itemWords = #"(?:\bitems?\b|\bartikel|\bpolo[žz]k|\bpozycj|\barticles?\b|\bart[íi]culos?\b|\barticoli\b|\bartigos?\b|\bks\b|\bstk\b|\bpcs\b)"#

    /// The amount on the first total line. A keyword counts only at the start of a word, so
    /// "Subtotal", "Zwischensumme" or the Italian "consuma" don't. Net, tax and item-count lines are
    /// passed over while a line with the amount paid exists.
    private static func totalPrice(in lines: [String]) -> Double? {
        let pattern = #"(?<!\p{L})(?:"# + totalKeywords.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|") + ")"
        func has(_ pattern: String, _ line: String) -> Bool {
            line.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
        let totals = lines.filter { has(pattern, $0) }
        let paid = totals.filter { line in
            if has(taxIncluded, line) { return true }
            if has(taxOrNet, line) { return false }
            // "Total items: 3" holds only the count; "Celkem 3 ks 1 500 Kč" also holds the price.
            if has(itemWords, line), numberCount(in: line) == 1 { return false }
            return true
        }
        for line in paid + totals {
            if let value = lastNumber(in: line) { return value }
        }
        return nil
    }

    /// Currency marks per ISO code. Codes are matched as whole words; symbols anywhere.
    private static let currencyMarks: [(code: String, patterns: [String])] = [
        ("CZK", [#"\bCZK\b"#, #"\bK[čc]\b"#]),
        ("EUR", [#"\bEUR\b"#, "€", #"\b(?:euro|eura|eiro)\b"#]),
        ("USD", [#"\bUSD\b"#, #"\$"#]),
        ("GBP", [#"\bGBP\b"#, "£"]),
        ("PLN", [#"\bPLN\b"#, #"\bzł\b"#]),
        ("CHF", [#"\bCHF\b"#]),
        // "Ft" only as written in Hungary, not "6 ft" of cable. "lei" only after an amount or in capitals:
        // the Italian "per lei 50ml" is not Romanian lei.
        ("HUF", [#"\bHUF\b"#, #"(?-i)\b(?:Ft|FT)\b"#]),
        ("SEK", [#"\bSEK\b"#]), ("NOK", [#"\bNOK\b"#]), ("DKK", [#"\bDKK\b"#]),
        ("RON", [#"\bRON\b"#, #"\d\s*lei\b"#, #"(?-i)\bLEI\b"#]), ("BGN", [#"\bBGN\b"#, #"\bлв\b"#]),
        ("CAD", [#"\bCAD\b"#]), ("AUD", [#"\bAUD\b"#]), ("JPY", [#"\bJPY\b"#, "¥"]),
    ]

    /// The currency the receipt is in: the one whose marks appear most often (ties → nil).
    static func currency(in text: String) -> String? {
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        var counts: [(String, Int)] = []
        for (code, patterns) in currencyMarks {
            var count = 0
            for pattern in patterns {
                // Codes are upper case on receipts; words like "euro" or "Kč" can be any case.
                let options: NSRegularExpression.Options = pattern.contains(code) ? [] : [.caseInsensitive]
                if let regex = try? NSRegularExpression(pattern: pattern, options: options) {
                    count += regex.numberOfMatches(in: text, range: range)
                }
            }
            if count > 0 { counts.append((code, count)) }
        }
        let sorted = counts.sorted { $0.1 > $1.1 }
        guard let best = sorted.first else { return nil }
        if sorted.count > 1, sorted[1].1 == best.1 { return nil }
        return best.0
    }

    private static func validCurrency(_ code: String) -> String? {
        let upper = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return Locale.commonISOCurrencyCodes.contains(upper) ? upper : nil
    }

    /// Thousands grouped by a space, a dot or a comma ("12 490,00", "1.299,99", "1,299.99"), or
    /// not grouped at all ("1299.00"). A group needs exactly 3 digits, so "12.99" stays decimal.
    private static let numberPattern = #"(?<!\d)(\d{1,3}(?:[  .,]\d{3})+|\d+)(?:[.,](\d{1,2}))?(?!\d)"#

    private static func numberCount(in line: String) -> Int {
        guard let regex = try? NSRegularExpression(pattern: numberPattern) else { return 0 }
        return regex.numberOfMatches(in: line, range: NSRange(location: 0, length: (line as NSString).length))
    }

    private static func lastNumber(in line: String) -> Double? {
        let pattern = numberPattern
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = line as NSString
        guard let match = regex.matches(in: line, range: NSRange(location: 0, length: ns.length)).last else { return nil }
        let whole = ns.substring(with: match.range(at: 1))
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\u{00A0}", with: "")
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: ",", with: "")
        var number = whole
        if match.range(at: 2).location != NSNotFound {
            number += "." + ns.substring(with: match.range(at: 2))
        }
        return Double(number)
    }

    /// "S/N: C02XK1ABJG5J", "Sériové číslo: …", "IMEI 356789012345678".
    static func serialNumber(in text: String) -> String? {
        let pattern = #"(?<![\p{L}\d])(?:S/N|SN|N/S|sériové číslo|seriove cislo|výrobní číslo|vyrobni cislo|výrobné číslo|vyrobne cislo|serial(?: number| no\.?)?|seriennummer|serien-nr\.?|serienummer|numer seryjny|num[ée]ro de s[ée]rie|n° de s[ée]rie|n[úu]mero de s[ée]rie|numero di serie|IMEI)\s*[:#.]?\s*([A-Z0-9][A-Z0-9-]{4,29})\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let value = ns.substring(with: match.range(at: 1))
        // A real serial has digits in it; this skips words like "SN: ANO".
        return value.rangeOfCharacter(from: .decimalDigits) == nil ? nil : value.uppercased()
    }

    /// Units after a number: months or years in the app's languages.
    private static let unit = #"(měsíc\w*|mesic\w*|mesiac\w*|miesi\w*|mies\.?|meses|mesi|mese|mês|mois|maand\w*|měs\.?|mes\.?|m\.|let|lata|lat|roky|rok\w*|years?|yrs?|months?|mo\.?|monat\w*|mon\.?|jahr\w*|j\.|jaar|ans?|ann[io]|años?|anos?)"#

    private static func months(_ n: Int, _ unit: String) -> Int {
        let u = unit.lowercased()
        let years = u.hasPrefix("let") || u.hasPrefix("lat") || u.hasPrefix("rok") || u.hasPrefix("year") || u.hasPrefix("yr")
            || u.hasPrefix("jahr") || u == "j." || u == "jaar" || u.hasPrefix("an") || u.hasPrefix("añ")
        return years ? n * 12 : n
    }

    /// Total warranty in months and whether it was extended beyond the legal 24 months.
    /// "Prodloužená záruka o 3 roky" or "+1 rok záruky" add to the legal 24 months;
    /// "Záruka 36 měsíců" or "5 let záruka" is the whole length. The longest one found wins,
    /// since a receipt often lists the legal warranty and the bought extension separately.
    static func warranty(in text: String) -> (months: Int, extended: Bool)? {
        let word = #"(?:záruk|zaruk|garan|gwarancj|gewährleist|gewahrleist|warrant)\w*"#
        let extensionWord = #"(?:prodlouž|prodlouz|rozšíř|rozsir|predĺž|predlz|rozšír|przedłuż|przedluz|rozszerz|extended|extra|verlänger|verlanger|erweitert|verleng|uitgebreid|estendid|extendid|ampliad|prolongad|prolungat|estes|étendu|etendu|prolongé|prolonge)\w*"#
        var found: [Int] = []

        // Added on top: "+3 roky záruky", "prodloužená záruka o 3 roky", "extended warranty +2 years".
        let added = [
            #"\+\s*(\d{1,2})\s*"# + unit + #"\s*(?:\w+\s+)?"# + word,
            extensionWord + #"\s+"# + word + #"\D{0,6}?(?:\+|\bo\b|\bby\b|\bum\b)\s*(\d{1,2})\s*"# + unit,
            word + #"\s*\+\s*(\d{1,2})\s*"# + unit,
            // "Garantia estendida + 2 anos", "garanzia estesa +1 anno": the word comes first.
            word + #"\s+"# + extensionWord + #"\D{0,6}?(?:\+|\bo\b|\bby\b|\bum\b)\s*(\d{1,2})\s*"# + unit,
        ]
        for pattern in added {
            for (n, u) in matches(pattern, in: text) {
                let total = 24 + months(n, u)
                if (25...240).contains(total) { found.append(total) }
            }
        }

        // The whole length: "Záruka 36 měsíců", "záruka: 2 roky", "5 let záruka".
        let whole = [
            word + #"\D{0,12}?(\d{1,3})\s*"# + unit + #"(?!\w)"#,
            #"(\d{1,2})\s*"# + unit + #"\s+(?:\w+\s+)?"# + word,
        ]
        for pattern in whole {
            for (n, u) in matches(pattern, in: text) {
                let total = months(n, u)
                if (1...240).contains(total) { found.append(total) }
            }
        }

        guard let best = found.max() else { return nil }
        // Past the legal 24 months it's an extension, whether bought or the maker's own.
        return (best, best > 24)
    }

    private static func matches(_ pattern: String, in text: String) -> [(Int, String)] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            guard m.numberOfRanges >= 3, let n = Int(ns.substring(with: m.range(at: 1))) else { return nil }
            return (n, ns.substring(with: m.range(at: 2)))
        }
    }
}
