import SwiftUI
import Observation
import InvestCore

enum JourneyRoute:Hashable {
    case retirementReserve, retirementPayments, incomeCalendar, futureIncome, portfolioCoverage
    case incomeAssets,otherAssets,allAssets,jointAssets,individualAssets
    case assetKind(IncomeAssetKind)
    case settings,market,planEditor,scenarios,classification,contributions,coverage,importHistory,month(Date),receipt(String)
}
@MainActor @Observable final class AppRouter {
    var tab:AppTab = .today
    var paths:[AppTab:[JourneyRoute]]=[:]
    var showImport=false
    var radarSection:RadarSection = .today
    func open(_ route:JourneyRoute,in tab:AppTab?=nil) {if let tab {self.tab=tab};paths[self.tab,default:[]].append(route)}
    func action(_ destination:JourneyActionDestination) {
        switch destination {
        case .importData:showImport=true
        case .configurePlan:open(.planEditor,in:.lifePlan)
        case .contribution:open(.contributions,in:.lifePlan)
        case .classification:open(.classification,in:.portfolio)
        case .coverage:open(.coverage,in:.income)
        case .allocation:tab = .radar;radarSection = .allocation
        case .maturity:tab = .radar;radarSection = .today
        case .plan:open(.scenarios,in:.lifePlan)
        case .receipts:tab = .income
        }
    }
}
struct JourneyDestination:View {
    let route:JourneyRoute
    var body:some View {
        switch route {
        case .retirementReserve: EmergencyReserveView()
        case .retirementPayments: RetirementPaymentsView()
        case .incomeCalendar: IncomeCalendarView()
        case .futureIncome: FutureIncomeSimulatorView()
        case .portfolioCoverage: PortfolioCoverageView()
        case .incomeAssets:IncomeAssetsView(mode:.income)
        case .otherAssets:IncomeAssetsView(mode:.others)
        case .allAssets:IncomeAssetsView()
        case .assetKind(let kind):IncomeAssetsView(initialKind: kind)
        case .jointAssets:IncomeAssetsView(joint:true)
        case .individualAssets:IncomeAssetsView(individual:true)
        case .settings:SettingsView()
        case .market:MarketView()
        case .planEditor:LifePlanEditorView()
        case .scenarios:JourneyScenarioView()
        case .classification:AssetPurposeView()
        case .contributions:ContributionView()
        case .coverage:IncomeCoverageView()
        case .importHistory:ImportHistoryView()
        case .month(let date):IncomeMonthView(month:date)
        case .receipt(let id):ReceiptDetailView(id:id)
        }
    }
}
