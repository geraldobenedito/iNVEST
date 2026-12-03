import XCTest
@testable import InvestCore

final class PortfolioTimelineTests: XCTestCase {
    private func point(_ date: String, _ total: Decimal) -> ValuationSnapshot {
        .init(date: B3Importer.parseDate(date)!, total: total, source: "Fixture")
    }
    func testPeriodsAnchorToLatestSnapshotAndKeepExactBoundary() {
        let history = [point("24/11/2025", 100), point("24/10/2025", 80), point("23/10/2025", 70), point("24/08/2025", 60)]
        XCTAssertEqual(PortfolioTimeline.points(history, period: .month).map(\.total), [80, 100])
        XCTAssertEqual(PortfolioTimeline.points(history, period: .quarter).map(\.total), [60, 70, 80, 100])
        XCTAssertEqual(PortfolioTimeline.points(history, period: .all).map(\.total), [60, 70, 80, 100])
    }
    func testNoInventedValuesOrChangeWithInsufficientHistory() {
        XCTAssertTrue(PortfolioTimeline.points([], period: .halfYear).isEmpty)
        XCTAssertNil(PortfolioTimeline.balanceChange([]))
        XCTAssertNil(PortfolioTimeline.balanceChange([point("24/11/2026", 100)]))
        XCTAssertNil(PortfolioTimeline.balanceChange([point("24/11/2026", 100), point("24/11/2026", 200)]))
    }
    func testBalanceChangeIsDecimalAbsoluteAndHandlesWithdrawalsAndZero() {
        XCTAssertEqual(PortfolioTimeline.balanceChange([point("24/11/2026", 0), point("24/10/2026", Decimal(string: "100.20")!)]), Decimal(string: "-100.20"))
        XCTAssertEqual(PortfolioTimeline.balanceChange([point("24/10/2026", 0), point("24/11/2026", 200)]), 200)
    }

    func testNetWorthPreservesObservedDatesAndReplacesTheSameDayOnly() throws {
        var portfolio = Portfolio()
        var history: [ValuationSnapshot] = []
        let first = B3Importer.parseDate("23/11/2026")!
        let second = B3Importer.parseDate("26/11/2026")!
        XCTAssertFalse(PortfolioTimeline.recordNetWorth(JourneyEngine.assets(portfolio), at: first, in: &history))

        var property = PropertyAsset()
        property.value = 500_000
        var loan = Liability()
        loan.balance = 200_000
        portfolio.wealthState.properties = [property]
        portfolio.wealthState.liabilities = [loan]
        XCTAssertTrue(PortfolioTimeline.recordNetWorth(JourneyEngine.assets(portfolio), at: first, in: &history))
        let originalID = try XCTUnwrap(history.first?.id)
        XCTAssertEqual(history.first?.total, 300_000)
        XCTAssertEqual(history.first?.isPartial, true)

        portfolio.availableCash = 1_000
        let secondObservation = first.addingTimeInterval(60)
        XCTAssertTrue(PortfolioTimeline.recordNetWorth(JourneyEngine.assets(portfolio), at: secondObservation, in: &history))
        XCTAssertFalse(PortfolioTimeline.recordNetWorth(JourneyEngine.assets(portfolio), at: secondObservation, in: &history))
        XCTAssertEqual(history.first?.id, originalID)
        XCTAssertEqual(history.first?.isPartial, false)

        portfolio.wealthState.liabilities[0].balance = 190_000
        XCTAssertTrue(PortfolioTimeline.recordNetWorth(JourneyEngine.assets(portfolio), at: second, in: &history))
        XCTAssertFalse(PortfolioTimeline.recordNetWorth(JourneyEngine.assets(portfolio), at: first, in: &history))
        XCTAssertEqual(history.map(\.date), [secondObservation, second])
        XCTAssertEqual(history.map(\.total), [301_000, 311_000])
        XCTAssertEqual(PortfolioTimeline.balanceChange(history), 10_000)
    }
}
