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
}
