import Foundation
import XCTest
@testable import InvestCore

final class RetirementIncomeTests: XCTestCase {
    private func date(_ year: Int, _ month: Int = 1, _ day: Int = 1) -> Date {
        JourneyEngine.calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private func position(_ id: String, _ title: String, quantity: Decimal = 1, value: Decimal = 12_000) -> Position {
        Position(id: id, symbol: title, name: title, institution: "Custodiante", assetClass: .fixedIncome,
                 quantity: quantity, marketValue: value, asOf: date(2026))
    }

    private func payment(for p: Portfolio, id: String, first: Date, count: Int, net: Decimal? = 200) -> PositionPayment {
        .init(id: "position:" + id, ownershipKey: StrategicPlanEngine.ownershipKey(p, assetID: "position:" + id),
              first: first, kind: .amortization, interval: 1, count: count, netPerUnit: net,
              integralNominalValue: 120_000, source: "Referência fictícia", reference: date(2026))
    }

    func testSimulatorHistoricalReferenceUsesLinkedPortfolioIncomeAndScalesItsCapital() throws {
        var portfolio = Portfolio()
        portfolio.positions = [
            .init(id: "br", symbol: "TEST3", name: "Ação de teste", institution: "XP", assetClass: .brazilStocks,
                  quantity: 10, marketValue: 10_000, asOf: date(2026)),
            .init(id: "other", symbol: "XYZB11", name: "Fundo exterior", institution: "XP", assetClass: .global,
                  quantity: 10, marketValue: 20_000, asOf: date(2026))
        ]
        portfolio.movements = [
            .init(date: date(2026, 4), symbol: "TEST3", institution: "XP", kind: .income,
                  description: "Dividendo", quantity: 10, amount: 600),
            .init(date: date(2026, 12, 3), symbol: "TEST3", institution: "XP", kind: .income,
                  description: "Dividendo", quantity: 10, amount: 200),
            .init(date: date(2026, 2), symbol: "XYZB11", institution: "XP", kind: .income,
                  description: "Dividendo", quantity: 10, amount: 750)
        ]
        let dashboard = JourneyEngine.dashboard(portfolio, scope: .family, now: date(2026, 12, 10))
        let insights = PortfolioIncomeInsights(portfolio, dashboard: dashboard)
        let reference = try XCTUnwrap(insights.paymentReferences[.brazilEquity])
        XCTAssertEqual(reference.received, 600)
        XCTAssertEqual(reference.valuation, 10_000)
        XCTAssertEqual(reference.annualPercent, 6)
        XCTAssertEqual(reference.monthlyAmount(for: 50_000), 250)
        XCTAssertTrue(reference.isPartial)
        XCTAssertEqual(reference.period.start, date(2025, 12))
        XCTAssertNil(insights.paymentReferences[.unknown])
    }

    func testSeriesSchedulesAndRounding() throws {
        let p = Portfolio()
        for (count, end) in [(60, date(2034, 12, 15)), (240, date(2049, 12, 15))] {
            let first = date(2030, 1, 15)
            let series = payment(for: p, id: "title", first: first, count: count)
            let payments = RetirementIncomeEngine.dates(for: series, from: date(2026), through: .distantFuture)
            XCTAssertEqual(payments.count, count)
            XCTAssertEqual(payments.first?.1, first)
            XCTAssertEqual(payments.last?.1, end)
            XCTAssertEqual(payments.compactMap { series.grossUnit(at: $0.0) }.reduce(0, +), 120_000)
            let remaining = RetirementIncomeEngine.dates(for: series, from: date(2031), through: .distantFuture)
            XCTAssertEqual(remaining.count, count - 12)
            XCTAssertEqual(remaining.first?.0, 12)
        }
        XCTAssertEqual(PaymentPattern.detect(position("income", "Tesouro RendA+ 2030")), .retirement)
        XCTAssertEqual(PaymentPattern.detect(position("education", "Tesouro Educa+ 2030")), .education)
        XCTAssertEqual(PaymentPattern.suggestedConversion(position("education", "Tesouro Educa+ 2030")), date(2030, 1, 15))
        XCTAssertEqual(PaymentPattern.detect(position("coupon", "Tesouro IPCA+ com Juros Semestrais 2035")), .coupon)
        XCTAssertEqual(InvestmentExposure.classify(position("local", "DIVO11")), .brazilEquity)
        XCTAssertEqual(InvestmentExposure.classify(position("global", "WRLD11")), .globalEquity)
    }

    private var workbookExample: IncomeSimulation {
        var fii = IncomeSimulation.Allocation(name: "FIIs", exposure: .realEstate, percent: 70,
                             method: .distributions, annualCashPercent: Decimal(string: "12.9"))
        fii.reinvestPercent = 30
        return .init(capital: 5_000_000, allocations: [
            fii, .init(name: "Previdência", percent: 15), .init(name: "Internacional", percent: 15)
        ])
    }

    func testWorkbookExampleAndWithdrawals() throws {
        let example = try XCTUnwrap(workbookExample.calculate())
        XCTAssertEqual(example.months.first?.total, Decimal(string: "26337.50"))
        XCTAssertEqual(example.months.first?.withdrawals, 0)
        let sale = IncomeSimulation.Allocation(name: "ETF", exposure: .globalEquity, percent: 100,
                                               method: .withdrawals, annualCashPercent: 12)
        var input = IncomeSimulation(capital: 10_000, start: date(2026), allocations: [sale])
        let result = try XCTUnwrap(input.calculate())
        XCTAssertEqual(result.months.first?.balance, 9_900)
        XCTAssertEqual(result.months.first?.withdrawals, 100)
        XCTAssertEqual(result.months.first?.distributions, 0)
        XCTAssertEqual(result.months[100].total, 0)
        input.allocations[0].percent = 99
        XCTAssertNil(input.calculate())
        input.allocations[0].percent = 100
        input.equityShock = 30
        XCTAssertEqual(input.calculate()?.months.first?.withdrawals, 70)
    }

    func testSimulatorShowsTheEndOfALongFutureIncomeStream() throws {
        var title = IncomeSimulation.Allocation(name: "RendA+", exposure: .brazilFixedIncome,
                                                percent: 100, method: .retirementBond)
        title.conversion = date(2046)
        title.unitPrice = 1_000
        title.netInstallmentPerUnit = 5
        let input = IncomeSimulation(capital: 10_000, start: date(2026), allocations: [title])
        let result = try XCTUnwrap(input.calculate())
        XCTAssertEqual(result.months.count, 481)
        XCTAssertEqual(result.months[239].total, 0)
        XCTAssertEqual(result.months[240].total, 50)
        XCTAssertEqual(result.months[479].total, 50)
        XCTAssertEqual(result.months[480].total, 0)
    }

    func testADeclaredTreasuryPaymentPreservesLegacyInputsAndRespectsTheTerm() throws {
        var row = IncomeSimulation.Allocation(name: "Educa+", exposure: .brazilFixedIncome,
                                               percent: 100, method: .educationBond)
        row.unitPrice = 100
        row.netInstallmentPerUnit = 4
        row.conversion = date(2030, 2)
        var simulation = IncomeSimulation(capital: 50_000, start: date(2030), allocations: [row])
        XCTAssertEqual(simulation.calculate()?.months[1].total, 2_000)
        simulation.allocations[0].monthlyInstallment = 1_800
        let data = try JSONEncoder().encode(simulation)
        let result = try XCTUnwrap(JSONDecoder().decode(IncomeSimulation.self, from: data).calculate())
        XCTAssertEqual(result.months[0].total, 0)
        XCTAssertEqual(result.months[1].total, 1_800)
        XCTAssertEqual(result.months[60].total, 1_800)
        XCTAssertEqual(result.months[61].total, 0)
        XCTAssertEqual(result.months[61].balance, 0)
    }

    func testReserveAndProgrammedCashKeepOpeningWealthAndReconcileBalances() throws {
        var p = Portfolio()
        p.availableCash = 60_000
        p.cashConfirmedAt = date(2026)
        p.journeyState.assets = [.init(id: "cash:solo", purpose: .accumulates, participatesInPlan: true)]
        p.positions = [position("income", "Tesouro RendA+ 2026")]
        var plan = LifePlan()
        plan.birthDate = date(1980, 2)
        plan.targetAge = 46
        plan.finalAge = 69
        plan.monthlyGoal = 200
        plan.monthlyContribution = 0
        plan.realReturn = 0
        plan.realIncomeRate = 1
        plan.confirmed = true
        plan.withdrawals = true
        p.wealthState.plan = plan
        var settings = RetirementSettings()
        settings.essentialExpenses = 8_000
        settings.reserve = [.init(id: "cash:solo", ownershipKey: StrategicPlanEngine.ownershipKey(p, assetID: "cash:solo"), amount: 48_000)]
        settings.payments = [payment(for: p, id: "income", first: date(2026, 2, 15), count: 240)]

        let legacy = try XCTUnwrap(StrategicPlanEngine.project(p, now: date(2026), estimateDate: false))
        let report = try XCTUnwrap(StrategicPlanEngine.project(p, now: date(2026), estimateDate: false, retirement: settings))
        XCTAssertEqual(settings.reserveTarget, 48_000)
        XCTAssertEqual(report.periods.first?.openingWealth, legacy.periods.first?.openingWealth)
        XCTAssertEqual(report.periods.first?.available, 12_000)
        XCTAssertEqual(report.periods.first?.scheduledCash, 0)
        XCTAssertEqual(report.period(in: date(2026, 2))?.scheduledCash, 200)
        XCTAssertEqual(report.period(in: date(2026, 2))?.conversions, 0)
        XCTAssertEqual(report.period(in: date(2046, 2))?.scheduledCash, 0)
        XCTAssertEqual(report.period(in: date(2046, 1))?.closingLocked ?? -1, 0, accuracy: 0.001)
        XCTAssertNil(legacy.periods.first?.scheduledCash)
        for row in report.periods {
            let accounted = row.openingWealth + row.growth + row.contributions + row.rent + row.pension
                + row.otherIncome + row.support - row.fundedSpending + row.conversionEffect
            XCTAssertEqual(row.closingWealth, accounted, accuracy: 0.001)
        }

        let oldPeriod = try XCTUnwrap(legacy.periods.first)
        let data = try JSONEncoder().encode(oldPeriod)
        let decoded = try JSONDecoder().decode(PlanPeriod.self, from: data)
        XCTAssertNil(decoded.scheduledCash)
        XCTAssertEqual(decoded.closingWealth, oldPeriod.closingWealth)
    }

    func testJointPositionsUseEachShareOnceInCalendar() throws {
        var p = Portfolio()
        let first = FamilyPerson(id: "one", name: "Um", cloudUserID: "one")
        let second = FamilyPerson(id: "two", name: "Dois", cloudUserID: "two")
        p.family = FamilyMetadata(id: "test", name: "Família", principal: first)
        p.family?.people.append(second)
        p.positions = [position("income", "Tesouro RendA+ 2026", quantity: 10)]
        p.family?.assignments["position:income"] = [.init(first.id, 60), .init(second.id, 40)]
        var settings = RetirementSettings()
        settings.payments = [payment(for: p, id: "income", first: date(2026, 2, 15), count: 240)]
        func forecast(_ scope: FamilyScope) -> FinancialPayment? {
            let dashboard = JourneyEngine.dashboard(p, scope: scope, now: date(2026, 2), includeLegacyProjection: false)
            return RetirementIncomeEngine.calendar(portfolio: p, scope: scope, dashboard: dashboard, settings: settings)
                .months.first?.entries.first
        }
        XCTAssertEqual(forecast(.family)?.net, 2_000)
        XCTAssertEqual(forecast(.person(first.id))?.net, 1_200)
        XCTAssertEqual(forecast(.person(second.id))?.net, 800)
        XCTAssertEqual(forecast(.person(second.id))?.owners, ["Dois"])
    }

    func testConfirmedAmortizationSuppressesOnlyMatchedForecast() throws {
        var p = Portfolio()
        p.positions = [position("income", "Tesouro RendA+ 2026")]
        p.movements = [.init(date: date(2026, 2, 15), symbol: p.positions[0].symbol, institution: "Custodiante",
                             kind: .other, description: "Amortização", quantity: 1, amount: 200)]
        var settings = RetirementSettings()
        settings.payments = [payment(for: p, id: "income", first: date(2026, 2, 15), count: 240)]
        let day = date(2026, 2, 15)
        let dashboard = JourneyEngine.dashboard(p, scope: .family, now: day, includeLegacyProjection: false)
        let report = RetirementIncomeEngine.calendar(portfolio: p, scope: .family, dashboard: dashboard, settings: settings)
        XCTAssertEqual(report.months.first?.entries.count, 1)
        XCTAssertEqual(report.months.first?.entries.first?.status, .received)
        XCTAssertEqual(report.months.first?.entries.first?.kind, .amortization)
        XCTAssertTrue(dashboard.receipts.isEmpty)
    }
}
