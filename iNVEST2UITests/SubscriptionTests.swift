import StoreKitTest
import XCTest

final class SubscriptionTests: XCTestCase {
    private let productID = "xiz.iNVEST.annual"

    @MainActor func testTrialPurchaseAndExpirationPreserveReadOnlyDataAndExport() async throws {
        continueAfterFailure = false
        let session = try SKTestSession(configurationFileNamed: "iNVEST")
        session.disableDialogs = true
        session.clearTransactions()
        session.timeRate = .oneRenewalEveryThirtySeconds
        defer { session.clearTransactions() }

        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.unlockedTestArguments + ["--ui-testing", "--test-subscription", "--demo", "--disable-market-network"]
        app.launch()

        let purchase = app.buttons["subscription-purchase"]
        XCTAssertTrue(purchase.waitForExistence(timeout: 12))
        XCTAssertTrue(purchase.label.contains("mês grátis"))
        XCTAssertTrue(app.staticTexts["subscription-price"].label.contains("59,90"))
        XCTAssertFalse(app.tabBars.buttons["Plano"].exists)

        for _ in 0..<4 where !purchase.isHittable { app.swipeUp() }
        XCTAssertTrue(purchase.isHittable)
        let paywall = XCTAttachment(screenshot: app.screenshot())
        paywall.name = "iNVEST-assinatura-anual-pt-BR"
        paywall.lifetime = .keepAlways
        add(paywall)

        purchase.tap()
        XCTAssertTrue(app.staticTexts["home-net-worth"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.tabBars.buttons["Plano"].exists)

        let transaction = try XCTUnwrap(session.allTransactions().first { $0.productIdentifier == productID })
        try session.disableAutoRenewForTransaction(identifier: transaction.identifier)
        XCTAssertTrue(purchase.waitForExistence(timeout: 50))
        XCTAssertFalse(purchase.label.contains("mês grátis"))
        XCTAssertFalse(app.tabBars.buttons["Plano"].exists)

        let archive = app.buttons["subscription-archive"]
        for _ in 0..<5 where !archive.isHittable { app.swipeUp() }
        archive.tap()
        XCTAssertTrue(app.navigationBars["Meus dados"].waitForExistence(timeout: 6))
        app.buttons["Patrimônio e investimentos"].tap()
        XCTAssertTrue(app.staticTexts["Patrimônio líquido conhecido"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["CDB EXEMPLO"].exists)
        app.navigationBars.buttons["Meus dados"].tap()
        let export = app.buttons["subscription-export"]
        for _ in 0..<4 where !export.isHittable { app.swipeUp() }
        export.tap()
        XCTAssertTrue(app.buttons["subscription-share"].waitForExistence(timeout: 6))
    }

    @MainActor func testPDFExportIsAvailableWithoutSubscription() throws {
        continueAfterFailure = false
        let session = try SKTestSession(configurationFileNamed: "iNVEST")
        session.disableDialogs = true
        session.clearTransactions()
        defer { session.clearTransactions() }

        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.unlockedTestArguments + [
            "--ui-testing", "--test-subscription", "--demo", "--disable-market-network"
        ]
        app.launch()

        let archive = app.buttons["subscription-archive"]
        XCTAssertTrue(archive.waitForExistence(timeout: 12))
        archive.tap()
        XCTAssertTrue(app.navigationBars["Meus dados"].waitForExistence(timeout: 6))
        let report = app.buttons["archive-export-pdf"]
        for _ in 0..<4 where !report.isHittable { app.swipeUp() }
        XCTAssertTrue(report.isHittable)
        report.tap()
        let generate = app.buttons["financial-report-generate"]
        XCTAssertTrue(generate.waitForExistence(timeout: 6))
        generate.tap()
        XCTAssertTrue(app.buttons["financial-report-share"].waitForExistence(timeout: 10))
    }
}
