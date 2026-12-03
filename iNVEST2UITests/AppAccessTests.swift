import XCTest

extension XCUIApplication {
    static let unlockedTestArguments = ["-iNVEST.AppAccessLock.enabled", "NO"]
}

final class AppAccessTests: XCTestCase {
    @MainActor
    func testExplicitOptOutStillAllowsOpeningAndIsShownInSettings() {
        let app = testApp()
        app.launchArguments += XCUIApplication.unlockedTestArguments
        app.launch()
        XCTAssertTrue(app.staticTexts["home-net-worth"].waitForExistence(timeout: 10))
        app.buttons["Perfil e ajustes"].tap()

        let protection = app.switches["app-access-setting"]
        for _ in 0..<4 where !protection.isHittable { app.swipeUp() }
        XCTAssertTrue(protection.isHittable)
        XCTAssertEqual(protection.value as? String, "0")
    }

    @MainActor
    func testDefaultProtectionHidesPortfolioAndSubscriptionArchiveWithoutAuthentication() {
        let app = testApp()
        app.launch()
        assertLocked(app)

        XCUIDevice.shared.press(.home)
        app.activate()
        assertLocked(app)

        app.terminate()
        app.launchArguments.append("--test-subscription")
        app.launch()
        assertLocked(app)
    }

    @MainActor
    private func testApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--demo", "--disable-market-network"]
        return app
    }

    @MainActor
    private func assertLocked(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.staticTexts["iNVEST bloqueado"].waitForExistence(timeout: 8), file: file, line: line)
        XCTAssertTrue(app.buttons["app-access-unlock"].exists, file: file, line: line)
        XCTAssertFalse(app.staticTexts["home-net-worth"].exists, file: file, line: line)
        XCTAssertFalse(app.buttons["subscription-archive"].exists, file: file, line: line)
    }
}
