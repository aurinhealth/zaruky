import XCTest
@testable import Zaruky

/// Rule-based receipt parsing. The scenarios were written blind by Gemini from the spec alone
/// (docs/ai-team.md, point 2), then checked against the code. Each test names the scenario.
final class ReceiptParserTests: XCTestCase {

    private func parse(_ text: String) -> ReceiptDraft { ReceiptParser.parseWithRules(text) }

    private func ymd(_ date: Date?) -> String? {
        guard let date else { return nil }
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    private var phoneIsUS: Bool { Locale.current.region?.identifier == "US" }

    // MARK: - Gemini round 1

    /// G1: thousands separated by a space, "Celkem k úhradě".
    func testThousandsWithSpace() {
        let d = parse("""
            Alza.cz a.s.
            Samsung Galaxy S24
            Celkem k úhradě: 12 490,00 Kč
            """)
        XCTAssertEqual(d.storeName, "Alza.cz a.s.")
        XCTAssertEqual(d.price, 12490.0)
        XCTAssertEqual(d.currencyCode, "CZK")
    }

    /// G1b: the same with a non-breaking space, as some OCR returns it.
    func testThousandsWithNonBreakingSpace() {
        XCTAssertEqual(parse("Alza\nCelkem: 12\u{00A0}490,00 Kč").price, 12490.0)
    }

    /// G2: the warranty end date comes first and is in the future, so the next date wins.
    func testFutureDateIsSkipped() {
        let d = parse("""
            DATART
            Platnost záruky do: 15.12.2099
            Datum prodeje: 10.12.2025
            Celkem: 3 990 Kč
            """)
        XCTAssertEqual(ymd(d.purchaseDate), "2025-12-10")
        XCTAssertEqual(d.price, 3990.0)
        XCTAssertEqual(d.currencyCode, "CZK")
    }

    /// G3: legal 24 months listed, plus a bought extension "o 3 roky" → 24 + 36.
    func testExtensionAddsToLegalWarranty() {
        let d = parse("""
            Alza.cz a.s.
            Pračka Bosch WGG244
            Záruka 24 měsíců
            Prodloužená záruka o 3 roky
            Celkem: 14 990 Kč
            """)
        XCTAssertEqual(d.warrantyMonths, 60)
        XCTAssertTrue(d.extendedWarranty)
    }

    /// G4: EUR and CZK both twice → no guess.
    func testCurrencyTieIsNil() {
        let d = parse("""
            MediaMarkt
            Notebook Lenovo
            1 000,00 EUR / 25 000,00 CZK
            Total: 1 000,00 EUR (25 000,00 CZK)
            """)
        XCTAssertNil(d.currencyCode)
        XCTAssertEqual(d.price, 25000.0)
    }

    /// G5: Spanish "cada" must not count as CAD; "euro" counts in any case.
    func testSpanishCadaIsNotCAD() {
        let d = parse("""
            MediaMarkt España
            2 unidades a 10 euro cada una
            Total: 20,00 euro
            """)
        XCTAssertEqual(d.currencyCode, "EUR")
        XCTAssertEqual(d.price, 20.0)
    }

    /// G6: a slash date with both numbers ≤ 12 follows the phone's region.
    func testSlashDateFollowsRegion() {
        let d = parse("""
            Apple Store
            Date: 04/11/2025
            Total: $999.00
            """)
        XCTAssertEqual(ymd(d.purchaseDate), phoneIsUS ? "2025-04-11" : "2025-11-04")
        XCTAssertEqual(d.price, 999.0)
        XCTAssertEqual(d.currencyCode, "USD")
    }

    /// G7: "S/N: ANO" has no digit, so the next label's serial wins, upper-cased.
    func testSerialSkipsWordWithoutDigit() {
        let d = parse("""
            DATART
            S/N: ANO
            Sériové číslo: ab-90421-cz
            Celkem: 899 Kč
            """)
        XCTAssertEqual(d.serialNumber, "AB-90421-CZ")
    }

    /// G8: exactly 24 months is the legal warranty, not an extension.
    func testTwoYearsIsNotExtended() {
        let d = parse("""
            MediaMarkt Deutschland
            Kaffeemaschine DeLonghi
            Garantie 2 Jahre
            Summe: 499,00 €
            """)
        XCTAssertEqual(d.warrantyMonths, 24)
        XCTAssertFalse(d.extendedWarranty)
        XCTAssertEqual(d.currencyCode, "EUR")
        XCTAssertEqual(d.price, 499.0)
    }

    /// G9: 31.02. does not exist (OCR misread). It must be skipped, not rolled over to 3 March.
    func testImpossibleDateIsSkipped() {
        let d = parse("""
            IKEA Polska
            Data: 31.02.2025
            Wystawiono: 2025-03-14
            Razem: 549,00 zł
            """)
        XCTAssertEqual(ymd(d.purchaseDate), "2025-03-14")
        XCTAssertEqual(d.price, 549.0)
        XCTAssertEqual(d.currencyCode, "PLN")
    }

    /// G10: spaces around slashes, two-digit year, "À PAYER", one decimal digit.
    func testFrenchReceiptWithOCRSpaces() {
        let d = parse("""
            Fnac France
            Date : 18 / 05 / 25
            À PAYER : 129,5 €
            """)
        XCTAssertEqual(ymd(d.purchaseDate), "2025-05-18")
        XCTAssertEqual(d.price, 129.5)
        XCTAssertEqual(d.currencyCode, "EUR")
    }

    /// G11: the last number on the total line, not the quantity.
    func testLastNumberOnTotalLine() {
        let d = parse("Saturn\nGesamt 2 Stk. 199,95 EUR")
        XCTAssertEqual(d.price, 199.95)
        XCTAssertEqual(d.currencyCode, "EUR")
    }

    /// G12: an empty first line is not the store name.
    func testStoreNameSkipsEmptyLines() {
        let d = parse("\n   \nAllegro.pl sp. z o.o.\nDo zapłaty: 89,99 PLN")
        XCTAssertEqual(d.storeName, "Allegro.pl sp. z o.o.")
        XCTAssertEqual(d.price, 89.99)
        XCTAssertEqual(d.currencyCode, "PLN")
    }

    /// G13: a 4-character "serial" is too short; "IMEI." with a dot is a label.
    func testShortSerialSkippedImeiWithDot() {
        let d = parse("""
            MediaMarkt
            SN: A12B
            IMEI. 358240051111110
            Total: 699.00 EUR
            """)
        XCTAssertEqual(d.serialNumber, "358240051111110")
    }

    /// G14: "25 let záruka" is 300 months, outside 1–240, so the 2 years elsewhere win.
    func testWarrantyOutOfRangeIsIgnored() {
        let d = parse("""
            IKEA Česká republika
            Kuchyňská linka - 25 let záruka
            Spotřebič - záruka 2 roky
            Celkem: 18 500 Kč
            """)
        XCTAssertEqual(d.warrantyMonths, 24)
        XCTAssertFalse(d.extendedWarranty)
    }

    /// G15: dot dates are always day first, also on US phones.
    func testDotDateIsDayFirstEverywhere() {
        let d = parse("Best Buy\nInvoice 04.11.2025\nTotal: 250.00 USD")
        XCTAssertEqual(ymd(d.purchaseDate), "2025-11-04")
        XCTAssertEqual(d.price, 250.0)
        XCTAssertEqual(d.currencyCode, "USD")
    }

    // MARK: - Gemini round 2: totals, currency words, other languages

    /// R1: "Subtotal" is before tax; the price is the "Total" line.
    func testSubtotalIsNotThePrice() {
        let d = parse("""
            Amazon UK
            Sony WH-1000XM5
            Subtotal: 249.17
            VAT 20%: 49.83
            Total: £299.00
            """)
        XCTAssertEqual(d.price, 299.0)
        XCTAssertEqual(d.currencyCode, "GBP")
    }

    /// R2: "Total items: 3" is a count, not the price.
    func testItemCountIsNotThePrice() {
        let d = parse("Argos\nTotal items: 3\nTotal: £149.99")
        XCTAssertEqual(d.price, 149.99)
        XCTAssertEqual(d.currencyCode, "GBP")
    }

    /// R3: Czech receipts list the amount without VAT first.
    func testAmountWithoutVATIsNotThePrice() {
        let d = parse("""
            Alza.cz a.s.
            Celkem bez DPH: 8 256,20 Kč
            DPH 21%: 1 733,80 Kč
            Celkem k úhradě: 9 990,00 Kč
            """)
        XCTAssertEqual(d.price, 9990.0)
        XCTAssertEqual(d.currencyCode, "CZK")
    }

    /// R4: "suma" inside the Italian "Consuma" is not a total keyword.
    func testKeywordInsideAnotherWord() {
        let d = parse("""
            Esselunga Italia
            Caffè Lavazza - Consuma entro 30 giorni
            Totale: 14,90 €
            """)
        XCTAssertEqual(d.price, 14.9)
        XCTAssertEqual(d.currencyCode, "EUR")
    }

    /// R5: the Italian "per lei" is not Romanian lei.
    func testItalianLeiIsNotRON() {
        let d = parse("""
            MediaWorld Italia
            Profumo per lei 50ml
            Confezione regalo per lei
            Totale: 65,00 €
            """)
        XCTAssertEqual(d.currencyCode, "EUR")
        XCTAssertEqual(d.price, 65.0)
    }

    /// R5b: a Romanian amount in lei still counts.
    func testRomanianLei() {
        XCTAssertEqual(parse("eMAG\nTotal: 1.299,99 lei").currencyCode, "RON")
    }

    /// R6: "6 ft" of cable is not Hungarian forint.
    func testFeetAreNotForint() {
        let d = parse("""
            Best Buy
            Belkin 6 ft HDMI Cable
            10 ft Extension Cord
            Total: $29.99
            """)
        XCTAssertEqual(d.currencyCode, "USD")
        XCTAssertEqual(d.price, 29.99)
    }

    /// R7: "Audio" and "sek" are not AUD and SEK.
    func testCodesInsideWords() {
        let d = parse("MediaMarkt\nAudio kabel 30 sek\nSumme: 19,99 €")
        XCTAssertEqual(d.currencyCode, "EUR")
        XCTAssertEqual(d.price, 19.99)
    }

    /// R8: Polish "mies." and "+3 lata" on top of the legal two years.
    func testPolishWarranty() {
        let d = parse("""
            Media Expert Polska
            Pralka Samsung
            Gwarancja 24 mies.
            Przedłużona gwarancja +3 lata
            Razem: 2 199,00 zł
            """)
        XCTAssertEqual(d.warrantyMonths, 60)
        XCTAssertTrue(d.extendedWarranty)
        XCTAssertEqual(d.price, 2199.0)
        XCTAssertEqual(d.currencyCode, "PLN")
    }

    /// R8b: the abbreviation "mies." alone.
    func testPolishMonthsAbbreviation() {
        XCTAssertEqual(parse("RTV Euro AGD\nGwarancja 36 mies.").warrantyMonths, 36)
    }

    /// R9: Portuguese "Garantia estendida + 2 anos" adds to the legal two years.
    func testPortugueseExtendedWarranty() {
        let d = parse("""
            Worten Portugal
            Televisor LG 55"
            Garantia estendida + 2 anos
            A pagar: 599,00 €
            """)
        XCTAssertEqual(d.warrantyMonths, 48)
        XCTAssertTrue(d.extendedWarranty)
        XCTAssertEqual(d.price, 599.0)
        XCTAssertEqual(d.currencyCode, "EUR")
    }

    /// R10: OCR broke the line between the number and the unit.
    func testWarrantyAcrossLineBreak() {
        let d = parse("""
            El Corte Inglés
            Batidora Philips
            Garantía 36
            meses
            Importe: 79,95 €
            """)
        XCTAssertEqual(d.warrantyMonths, 36)
        XCTAssertTrue(d.extendedWarranty)
        XCTAssertEqual(d.price, 79.95)
    }

    // MARK: - Found by Claude while checking Gemini's cases

    /// A price without a thousands separator was cut: "12490" read as 90, "1299.00" as 9.
    func testPriceWithoutThousandsSeparator() {
        XCTAssertEqual(parse("Datart\nCelkem 12490 Kč").price, 12490.0)
        XCTAssertEqual(parse("Currys\nTOTAL 1299.00 GBP").price, 1299.0)
    }

    /// Dot or comma as the thousands separator (DE, ES, IT, RO / UK, US).
    func testThousandsWithDotOrComma() {
        XCTAssertEqual(parse("Saturn\nSumme 1.299,99 €").price, 1299.99)
        XCTAssertEqual(parse("Saturn\nSumme 1.299 €").price, 1299.0)
        XCTAssertEqual(parse("Best Buy\nTotal 1,299.99").price, 1299.99)
        XCTAssertEqual(parse("Tesco\nTotal 12.99").price, 12.99)
    }

    // MARK: - Found by the independent check (Sonnet) of the fixes above

    // "EUR" was counted twice (code and word), so a real EUR/CZK tie wasn't a tie. Covered by G4.

    /// German totals where the keyword ends a longer word.
    func testGermanCompoundTotal() {
        XCTAssertEqual(parse("Saturn\nZwischensumme 100,00\nEndsumme 119,00 €").price, 119.0)
    }

    /// An item count with a real price stays; the tax line after it isn't the price.
    func testItemsWithPriceThenTaxLine() {
        XCTAssertEqual(parse("Fnac\nTotal (3 articles) 149,99 €\nTotal TVA 25,00").price, 149.99)
        XCTAssertEqual(parse("Alza\nCelkem 3 položky 2 499,00 Kč\nCelkem DPH 21 %: 433,70").price, 2499.0)
    }

    /// "Celkem vč. DPH" is the amount paid, even after "Celkem bez DPH".
    func testTotalWithTaxIncluded() {
        XCTAssertEqual(parse("Datart\nCelkem bez DPH 8 256,20\nCelkem vč. DPH 9 990,00 Kč").price, 9990.0)
    }

    /// Hungarian receipts in capitals, Romanian "LEI" before the number.
    func testForintAndLeiInCapitals() {
        XCTAssertEqual(parse("MediaMarkt\nÖSSZESEN: 12990 FT").currencyCode, "HUF")
        XCTAssertEqual(parse("Altex\nTOTAL LEI 59,99").currencyCode, "RON")
    }

    // MARK: - Found by Gemini reviewing this PR's diff

    /// A whole-crown total with an item count is the price, not the cash handed over after it.
    func testItemCountAndPriceOnOneLine() {
        XCTAssertEqual(parse("Tesco\nCelkem 3 ks 1 500 Kč\nZaplaceno 2 000 Kč").price, 1500.0)
    }
}

