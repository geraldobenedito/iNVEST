import Foundation
import InvestCore

struct FinancialReportSnapshot: Sendable {
    let now: Date
    let isDemo: Bool
    let title: String
    let individualFamilyScope: Bool
    let portfolio: Portfolio
    let dashboard: JourneyDashboard
    let composition: IncomeAssetBreakdown
    let incomeHistory: [RealizedIncomePeriod]
    let plan: StrategicPlanReport?
    let simulatedIncome: IncomeSimulation.Result?

    init(portfolio original: Portfolio, scope: FamilyScope, now: Date, isDemo: Bool,
         retirement: RetirementSettings = .init(), simulation: IncomeSimulation? = nil) {
        self.now = now
        self.isDemo = isDemo
        switch scope {
        case .family:
            title = original.family.map { "Família · " + $0.name } ?? "Carteira individual"
            individualFamilyScope = false
        case .person(let id):
            title = original.family?.people.first { $0.id == id && !$0.inactive }
                .map { "Visão individual · " + $0.name } ?? "Carteira individual"
            individualFamilyScope = original.family != nil
        }
        let scoped = JourneyEngine.scoped(original, scope)
        let dashboard = JourneyEngine.dashboard(original, scope: scope, now: now, includeLegacyProjection: false)
        portfolio = scoped
        self.dashboard = dashboard
        composition = IncomeAssetBreakdownEngine.build(dashboard.passive.assets.filter { !$0.asset.isCash })
        incomeHistory = JourneyEngine.realizedIncomeHistory(dashboard.receipts, yearly: false, now: now)
        plan = individualFamilyScope || Task.isCancelled ? nil : StrategicPlanEngine.project(original, now: now, estimateDate: false, retirement: retirement)
        simulatedIncome = individualFamilyScope || Task.isCancelled ? nil : simulation?.calculate()
    }

    var fileName: String {
        let values = JourneyEngine.calendar.dateComponents([.year, .month, .day], from: now)
        let day = String(format: "%04d-%02d-%02d", values.year ?? 0, values.month ?? 0, values.day ?? 0)
        return "iNVEST-Relatorio-\(day).pdf"
    }
}
