import XCTest

final class ReleaseScreenshotTests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor func testCaptureAppStoreScreens() throws {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.unlockedTestArguments + ["--ui-testing", "--demo", "--disable-market-network", "--plan-demo"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Início"].waitForExistence(timeout:10))
        XCTAssertTrue(app.staticTexts["home-net-worth"].waitForExistence(timeout:10))
        capture("00-inicio", app:app)
        tab("Renda",app:app);capture("05-proventos",app:app)
        app.buttons["Importar movimentação"].tap()
        XCTAssertTrue(app.buttons["Selecionar extrato"].waitForExistence(timeout:5))
        capture("02-importacao",app:app); app.buttons["Fechar"].tap()
        tab("Patrimônio",app:app)
        capture("01-patrimonio",app:app)
        app.buttons["Carteira de investimentos"].tap()
        XCTAssertTrue(app.buttons["portfolio-filter-all"].waitForExistence(timeout:5))
        capture("03-carteira",app:app)
        tab("Radar", app: app)
        capture("04-radar", app: app)
        app.segmentedControls.buttons["Operações"].tap()
        XCTAssertTrue(app.buttons["Planejar operação"].waitForExistence(timeout: 5))
        capture("07-planos", app: app)
        app.segmentedControls.buttons["Alocação"].tap()
        capture("08-alocacao", app: app)

        app.buttons["Mercado e indicadores"].tap()
        let selic = app.staticTexts["selic-current-value"]
        XCTAssertTrue(selic.waitForExistence(timeout: 5))
        capture("06-mercado", app: app)

        tab("Plano",app:app)
        capture("09-plano",app:app)

    }
    @MainActor private func tab(_ title: String, app: XCUIApplication) {
        let tab = app.tabBars.buttons[title]
        if tab.exists { tab.tap() }
        else { app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch.tap() }
    }
    @MainActor private func reveal(_ element: XCUIElement, app: XCUIApplication) {
        for _ in 0..<6 { if element.isHittable { return }; app.swipeUp() }
    }
    @MainActor private func capture(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
