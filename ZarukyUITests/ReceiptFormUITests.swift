import XCTest

/// Walks through the receipt form in the cases that screenshots can't show.
/// Runs on the sample data (`-demo`), so nothing touches iCloud.
final class ReceiptFormUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(_ arguments: String...) {
        app.launchArguments = ["-demo", "-AppleLanguages", "(cs)", "-AppleLocale", "cs_CZ"] + arguments
        app.launch()
    }

    private var form: XCUIElement { app.navigationBars["Nová účtenka"] }
    private var saveButton: XCUIElement { form.buttons["Uložit"] }
    private var readingDone: XCUIElement {
        app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Vyplněno'")).firstMatch
    }

    private func snapshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testReadingFillsPriceInItsOwnCurrency() {
        launch("-demoScreen", "scan")
        XCTAssertTrue(form.waitForExistence(timeout: 40))
        XCTAssertTrue(readingDone.waitForExistence(timeout: 40))
        XCTAssertEqual(app.textFields["Cena"].value as? String, "10990")
        XCTAssertTrue(saveButton.isEnabled)
    }

    func testCurrencyChangedDuringReadingLeavesPriceEmpty() {
        launch("-demoScreen", "scan", "-demoSlowRead")
        XCTAssertTrue(form.waitForExistence(timeout: 40))
        XCTAssertFalse(saveButton.isEnabled, "Saving has to wait for the reading")

        app.buttons.containing(NSPredicate(format: "label CONTAINS 'Česká koruna'")).firstMatch.tap()
        let euro = app.buttons.containing(NSPredicate(format: "label CONTAINS 'EUR'")).firstMatch
        XCTAssertTrue(euro.waitForExistence(timeout: 10))
        euro.tap()

        XCTAssertTrue(form.waitForExistence(timeout: 10))
        XCTAssertFalse(readingDone.exists, "The currency has to change while the receipt is still being read")
        XCTAssertTrue(readingDone.waitForExistence(timeout: 60))
        snapshot("currency-changed")
        XCTAssertNotEqual(app.textFields["Cena"].value as? String, "10990", "A CZK amount must not end up in euros")
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS[c] 'euro'")).firstMatch.exists)
        XCTAssertTrue(saveButton.isEnabled)
    }

    func testFailedSaveKeepsTheForm() {
        launch("-demoScreen", "scan", "-demoFailSave")
        XCTAssertTrue(readingDone.waitForExistence(timeout: 60))
        saveButton.tap()

        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        XCTAssertTrue(alert.label.contains("nepodařilo uložit"))
        snapshot("save-failed")
        alert.buttons["OK"].tap()

        XCTAssertTrue(form.exists, "The form stays open")
        XCTAssertEqual(app.textFields["Cena"].value as? String, "10990", "Nothing typed is lost")
        form.buttons["Zrušit"].tap()
        XCTAssertTrue(form.waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Apple Watch Series 10"].waitForExistence(timeout: 3), "The unsaved receipt isn't in the list")
    }

    func testCancelledFormAsksNothing() {
        launch("-demoScreen", "scan", "-demoPrompts")
        XCTAssertTrue(readingDone.waitForExistence(timeout: 60))
        form.buttons["Zrušit"].tap()
        XCTAssertTrue(form.waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Připomenout konec záruky?"].waitForExistence(timeout: 6))
        snapshot("cancelled")
    }

    func testSavedReceiptLandsAndAsksAboutReminders() {
        launch("-demoScreen", "scan", "-demoPrompts")
        XCTAssertTrue(readingDone.waitForExistence(timeout: 60))
        saveButton.tap()
        XCTAssertTrue(form.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Připomenout konec záruky?"].waitForExistence(timeout: 15))
        snapshot("reminder-after-save")
        app.buttons["Teď ne"].tap()
        // Under warranty: 98 950 Kč of samples and the new 10 990 Kč.
        let total = app.descendants(matching: .any).containing(NSPredicate(format: "label CONTAINS '109' AND label CONTAINS '940'")).firstMatch
        XCTAssertTrue(total.waitForExistence(timeout: 10))
        snapshot("saved")
        // Bringing the new card into view must not shift the list sideways.
        let card = app.buttons.containing(NSPredicate(format: "label CONTAINS 'iPhone 16 Pro'")).firstMatch
        XCTAssertTrue(card.exists)
        XCTAssertEqual(card.frame.minX, app.frame.width - card.frame.maxX, accuracy: 1)
    }

    func testPriceWithThousandsSeparatorIsSavedWhole() {
        launch("-demoScreen", "scan")
        XCTAssertTrue(readingDone.waitForExistence(timeout: 60))
        let price = app.textFields["Cena"]
        // The price is aligned right: tap behind its last digit, so that deleting clears it.
        price.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        price.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "1,250")
        XCTAssertEqual(price.value as? String, "1,250")
        saveButton.tap()
        XCTAssertTrue(form.waitForNonExistence(timeout: 10))
        // 98 950 Kč of samples and the new 1 250 Kč.
        let total = app.descendants(matching: .any).containing(NSPredicate(format: "label CONTAINS '100' AND label CONTAINS '200'")).firstMatch
        XCTAssertTrue(total.waitForExistence(timeout: 10))
    }
}
