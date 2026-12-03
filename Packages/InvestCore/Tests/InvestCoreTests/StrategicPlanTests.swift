import Foundation
import XCTest
@testable import InvestCore

final class StrategicPlanTests: XCTestCase {
    private let calendar = JourneyEngine.calendar
    private var today: Date { date(2026, 1, 1) }
    private let homeID = UUID(uuidString: "D238F21F-97A4-4E5B-AD2D-0F97668C0423")!
    private var homeKey: String { "property:" + homeID.uuidString }

    private func date(_ year: Int, _ month: Int, _ day: Int = 1) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private func asset(_ id: String, _ value: Decimal, maturity: Date? = nil) -> Position {
        Position(id: id, symbol: maturity == nil ? "TEST3" : "CDB", name: id,
                 assetClass: maturity == nil ? .brazilStocks : .fixedIncome,
                 quantity: 10, marketValue: value, asOf: today, maturity: maturity)
    }

    private func portfolio() -> Portfolio {
        var p = Portfolio()
        var plan = LifePlan()
        plan.confirmed = true
        plan.birthDate = date(1980, 7)
        plan.targetAge = 46
        plan.finalAge = 49
        plan.monthlyGoal = 2_000
        plan.monthlyContribution = 1_000
        plan.realReturn = 4
        plan.realIncomeRate = 3
        plan.withdrawals = true
        p.wealthState.plan = plan
        p.availableCash = 0
        p.cashConfirmedAt = today
        p.positions = [asset("stock", 30_000)]
        return p
    }

    private func withProperty(_ original: Portfolio) -> Portfolio {
        var p = original
        var property = PropertyAsset()
        property.id = homeID
        property.name = "Imóvel"
        property.value = 500_000
        property.rentalAmount = 900
        property.asOf = today
        p.wealthState.properties = [property]
        var debt = Liability()
        debt.balance = 300_000
        debt.propertyID = property.id
        debt.asOf = today
        p.wealthState.liabilities = [debt]
        var cost = CashEntry()
        cost.isExpense = true
        cost.recurring = true
        cost.amount = 100
        cost.propertyID = property.id
        cost.date = today
        p.wealthState.entries = [cost]
        return p
    }

    private func event(_ kind: PlanEventKind, id: String, in p: Portfolio, start: Date, amount: Decimal) throws -> PlanEvent {
        let item = try XCTUnwrap(StrategicPlanEngine.assets(p, now: today).first { $0.id == id })
        var result = PlanEvent(assetID: item.id, ownershipKey: item.ownershipKey, kind: kind, date: start)
        result.amount = amount
        return result
    }

    func testCurrentMonthUsesNetConfirmedAndKeepsMissingCapitalSeparateFromWealth() throws {
        var p = withProperty(portfolio())
        p.wealthState.plan?.monthlyGoal = 3_000
        p.journeyState.contributions = [
            .init(ownerID: nil, date: today, amount: 550, kind: .deposit),
            .init(ownerID: nil, date: today, amount: 25, kind: .withdrawal),
            .init(ownerID: nil, date: today, amount: 200, kind: .familyTransfer)
        ]
        let plan = try XCTUnwrap(StrategicPlanEngine.project(p, now: today))
        let first = try XCTUnwrap(plan.periods.first)
        XCTAssertEqual(first.openingWealth, 230_000, accuracy: 0.001)
        XCTAssertEqual(first.available, 30_000, accuracy: 0.001)
        XCTAssertEqual(plan.confirmedThisMonth, 525)
        XCTAssertEqual(plan.remainingThisMonth, 475)
        XCTAssertEqual(first.contributions, 475)
        XCTAssertNotNil(plan.firstShortfall)
        XCTAssertGreaterThan(try XCTUnwrap(plan.additionalMonthly), 0)
        XCTAssertTrue(plan.periods.allSatisfy { $0.closingAvailable >= 0 })
        XCTAssertFalse(plan.isOnTrack)
    }

    func testSaleKeepsOnlyNetProceedsAndStopsPropertyFlows() throws {
        let p = withProperty(portfolio())
        let when = date(2026, 4)
        var scenario = PlanScenario()
        scenario.events = [try event(.sale, id: homeKey, in: p, start: when, amount: 175_000)]
        let plan = try XCTUnwrap(StrategicPlanEngine.project(p, scenario: scenario, now: today))
        let row = try XCTUnwrap(plan.period(in: when))
        XCTAssertEqual(row.available - (plan.period(in: date(2026, 3))?.closingAvailable ?? 0), 175_000, accuracy: 0.001)
        XCTAssertEqual(row.property, 0)
        XCTAssertEqual(row.debt, 0)
        XCTAssertEqual(row.rent, 0)
        XCTAssertEqual(row.costs, 0)
        XCTAssertEqual(row.conversionEffect, -25_000, accuracy: 0.001)
        XCTAssertEqual(p.wealthState.liabilities.first?.balance, 300_000)
        XCTAssertTrue(plan.invalidEvents.isEmpty)
        for month in plan.periods {
            let reconciled = month.openingWealth + month.contributions + month.growth + month.rent
                + month.pension + month.otherIncome + month.support - month.fundedSpending + month.conversionEffect
            XCTAssertEqual(month.closingWealth, reconciled, accuracy: 0.001)
        }
    }

    func testRentOverrideKeepsCostsAndVacancyChangesOnlyRent() throws {
        let p = withProperty(portfolio())
        var scenario = PlanScenario()
        var rental = try event(.rent, id: homeKey, in: p, start: date(2026, 7), amount: 1_600)
        rental.atGoal = true
        scenario.events = [rental]
        let ordinary = try XCTUnwrap(StrategicPlanEngine.project(p, scenario: scenario, now: today, estimateDate: false))
        XCTAssertEqual(ordinary.goalPeriod?.rent, 1_600)
        XCTAssertEqual(ordinary.goalPeriod?.costs, 100)
        scenario.stress = .vacancy
        let stressed = try XCTUnwrap(StrategicPlanEngine.project(p, scenario: scenario, now: today, estimateDate: false))
        XCTAssertEqual(stressed.goalPeriod?.rent, 0)
        XCTAssertEqual(stressed.goalPeriod?.costs, 100)
        XCTAssertEqual(stressed.period(in: date(2027, 1))?.rent, 1_600)
        XCTAssertTrue(stressed.issues.isEmpty)
    }

    func testMaturityAndPensionDoNotCountLockedValueTwice() throws {
        var p = portfolio()
        p.positions.append(asset("fixed", 5_000, maturity: date(2026, 3, 16)))
        var retirement = asset("pension", 10_000)
        var brokerage = BrokerHolding(provider: .xp, securityKey: "retirement")
        brokerage.isPrivatePension = true
        retirement.brokerage = brokerage
        p.positions.append(retirement)
        var scenario = PlanScenario()
        scenario.events = [try event(.pension, id: "position:pension", in: p, start: date(2026, 5), amount: 300)]
        let plan = try XCTUnwrap(StrategicPlanEngine.project(p, scenario: scenario, now: today))
        XCTAssertEqual(plan.periods.first?.locked, 15_000)
        let beforeMaturity = try XCTUnwrap(plan.period(in: date(2026, 3)))
        XCTAssertEqual(beforeMaturity.conversions, 0)
        let maturity = try XCTUnwrap(plan.period(in: date(2026, 4)))
        XCTAssertGreaterThan(maturity.conversions, 5_000)
        XCTAssertEqual(maturity.netWorth, beforeMaturity.closingWealth, accuracy: 0.001)
        let pension = try XCTUnwrap(plan.period(in: date(2026, 5)))
        XCTAssertEqual(pension.locked, 0, accuracy: 0.001)
        XCTAssertEqual(pension.conversions, 0)
        XCTAssertEqual(pension.pension, 300)
        XCTAssertLessThan(pension.conversionEffect, -10_000)
    }

    func testRedemptionCannotAnticipateKnownMaturity() throws {
        var p = portfolio()
        p.positions.append(asset("fixed", 5_000, maturity: date(2026, 3, 16)))
        var draft = PlanScenario()
        draft.events = [try event(.redemption, id: "position:fixed", in: p, start: date(2026, 3, 15), amount: 5_000)]
        let report = try XCTUnwrap(StrategicPlanEngine.project(p, scenario: draft, now: today))
        XCTAssertEqual(report.invalidEvents, draft.events.map(\.id))
        XCTAssertEqual(report.period(in: date(2026, 3))?.conversions, 0)
        XCTAssertGreaterThan(report.period(in: date(2026, 4))?.conversions ?? 0, 5_000)
    }

    func testUnknownLiquidityAndOwnershipChangesRequireReview() throws {
        var p = portfolio()
        var fixed = asset("fixed", 15_000)
        fixed.assetClass = .fixedIncome
        p.positions.append(fixed)
        let base = try XCTUnwrap(StrategicPlanEngine.project(p, now: today))
        XCTAssertEqual(base.periods.first?.available, 30_000)
        XCTAssertEqual(base.periods.first?.locked, 15_000)
        XCTAssertTrue(base.issues.contains { $0.contains("Disponibilidade a conferir") })
        var scenario = PlanScenario()
        scenario.events = [try event(.redemption, id: "position:fixed", in: p, start: date(2026, 5), amount: 15_000)]

        var owner = FamilyPerson(id: "owner", name: "Titular", cloudUserID: "iCloud")
        owner.birthDate = date(1980, 7)
        p.family = FamilyMetadata(name: "Família", principal: owner)
        try FamilyLedger.assignUnowned(&p, to: owner.id)
        let changed = try XCTUnwrap(StrategicPlanEngine.project(p, scenario: scenario, now: today))
        XCTAssertEqual(changed.invalidEvents, scenario.events.map(\.id))
        XCTAssertEqual(changed.period(in: date(2026, 5))?.conversions, 0)
    }

    func testNewDateMovesRelativeActionsAndReducedReturnStartsToday() throws {
        let p = withProperty(portfolio())
        var scenario = PlanScenario()
        scenario.goal = date(2027, 1)
        scenario.stress = .lowerReturn
        var sale = try event(.sale, id: homeKey, in: p, start: date(2026, 2), amount: 180_000)
        sale.atGoal = true
        scenario.events = [sale]
        let base = try XCTUnwrap(StrategicPlanEngine.project(p, now: today))
        let variant = try XCTUnwrap(StrategicPlanEngine.project(p, scenario: scenario, now: today))
        XCTAssertEqual(base.periods.first?.openingWealth, variant.periods.first?.openingWealth)
        XCTAssertLessThan(try XCTUnwrap(variant.periods.first?.growth), try XCTUnwrap(base.periods.first?.growth))
        XCTAssertEqual(variant.period(in: base.goalDate)?.conversions, 0)
        XCTAssertEqual(variant.goalDate, date(2027, 1))
        XCTAssertEqual(variant.goalPeriod?.conversions, 180_000)
    }

    func testPartiallyParticipatingJointPropertyKeepsFullWealthAndRespectsShares() throws {
        var p = withProperty(portfolio())
        var owner = FamilyPerson(id: "one", name: "Titular", cloudUserID: "one")
        owner.birthDate = date(1980, 7)
        var guest = FamilyPerson(id: "two", name: "Convidado", cloudUserID: "two")
        guest.participatesInPlan = false
        p.family = FamilyMetadata(name: "Família", principal: owner)
        p.family?.people.append(guest)
        try FamilyLedger.assignUnowned(&p, to: owner.id)
        p.family?.assignments[homeKey] = [.init(owner.id, 50), .init(guest.id, 50)]
        let debt = try XCTUnwrap(p.wealthState.liabilities.first)
        let cost = try XCTUnwrap(p.wealthState.entries.first)
        p.family?.assignments["liability:" + debt.id.uuidString] = [.init(owner.id, 50), .init(guest.id, 50)]
        p.family?.assignments["entry:" + cost.id.uuidString] = [.init(owner.id, 50), .init(guest.id, 50)]
        p.familyCash = [.init(personID: owner.id, amount: 0, confirmedAt: today)]
        let base = try XCTUnwrap(StrategicPlanEngine.project(p, now: today))
        let property = try XCTUnwrap(base.assets.first { $0.id == homeKey })
        XCTAssertEqual(property.value, 500_000)
        XCTAssertEqual(property.includedValue, 250_000)
        XCTAssertEqual(base.periods.first?.openingWealth, 230_000)
        XCTAssertEqual(base.periods.first?.rent, 450)
        XCTAssertEqual(base.periods.first?.costs, 50)
        var sale = PlanScenario()
        sale.events = [try event(.sale, id: homeKey, in: p, start: date(2026, 5), amount: 95_000)]
        let result = try XCTUnwrap(StrategicPlanEngine.project(p, scenario: sale, now: today))
        let month = try XCTUnwrap(result.period(in: date(2026, 5)))
        XCTAssertEqual(month.property, 250_000)
        XCTAssertEqual(month.debt, 150_000)
        XCTAssertEqual(month.conversionEffect, -5_000)
    }

    func testInflationRequiresExactlyThePublishedMonths() {
        let january = date(2026, 1)
        let february = IndicatorPoint(date: date(2026, 2), value: 1)
        let march = IndicatorPoint(date: date(2026, 3), value: 2)
        XCTAssertEqual(PlanRealComparison.inflationFactor(reference: january, observed: date(2026, 3),
                                                           points: [march, february]), Decimal(string: "1.0302"))
        XCTAssertNil(PlanRealComparison.inflationFactor(reference: january, observed: date(2026, 3), points: [march]))
        XCTAssertNil(PlanRealComparison.inflationFactor(reference: january, observed: date(2026, 3), points: [february, february, march]))
        XCTAssertEqual(PlanRealComparison.inflationFactor(reference: january, observed: today, points: []), 1)
    }
}
