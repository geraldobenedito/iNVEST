import SwiftUI
import InvestCore

struct LifePlanView: View {
    @Environment(InvestStore.self) private var store
    @Environment(AppRouter.self) private var router
    @State private var section: Section = .summary
    @State private var opened: Detail?

    private enum Section: String, CaseIterable {
        case summary = "Resumo"
        case evolution = "Linha do tempo"
        case budget = "Renda desejada"
    }

    private enum Detail: String, Identifiable {
        case calculation, simulation, review, explanation
        var id: Self { self }
    }

    var body: some View {
        let portfolio = store.planningPortfolio
        let plan = portfolio.wealthState.plan
        let report = store.strategicPlan
        let workspace = store.planLocalFile
        Screen {
            Picker("Informações do plano", selection: $section) {
                ForEach(Section.allCases, id: \.self) { item in
                    Text(item.rawValue).accessibilityIdentifier(item == .evolution ? "plan-evolution-tab" : item.rawValue).tag(item)
                }
            }.pickerStyle(.segmented)

            if store.retirementReadError {
                Card {
                    Label("Configurações locais de renda a conferir", systemImage: "exclamationmark.triangle")
                    Text("A projeção disponível usa a carteira e o plano vigentes. O arquivo local de reserva e pagamentos foi preservado.")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
            }
            if section == .budget {
                if let plan {
                    PlanBudgetView(plan: plan, date: report?.referenceDate ?? Date(), hidden: store.hideValues)
                } else {
                    ContentUnavailableView("Defina sua renda desejada", systemImage: "list.clipboard",
                                           description: Text("Informe um valor mensal ou calcule a meta com suas despesas."))
                }
            } else if let report {
                if section == .summary {
                    Card {
                        let now = report.periods.first
                        let receiving = (now?.spending ?? 0) > 0
                        SectionHeading(title: receiving ? "Viver de renda" : "Construção do patrimônio",
                                       caption: receiving ? "De onde sai o dinheiro neste mês" : "O aporte e a proteção de hoje")
                        if receiving, let now {
                            PlanAmountRow(title: "Meta deste período", value: Decimal(now.spending), hidden: store.hideValues)
                            PlanAmountRow(title: "Falta de cobertura", value: Decimal(now.uncovered), hidden: store.hideValues)
                        } else {
                            PlanAmountRow(title: "Aporte planejado no mês", value: report.plannedMonthly, hidden: store.hideValues)
                        }
                        if let target = store.retirement.settings.reserveTarget, target > 0 {
                            let allocated = RetirementIncomeEngine.reserveAmounts(
                                store.retirement.settings, assets: report.assets, onlyInPlan: false).values.reduce(0, +)
                            PlanAmountRow(title: "Reserva confirmada", value: allocated, hidden: store.hideValues)
                            PlanAmountRow(title: "Meta da reserva", value: target, hidden: store.hideValues)
                        }
                    }
                    StrategicPlanSummary(report: report, isFamily: portfolio.family != nil, hidden: store.hideValues) {
                        opened = .calculation
                    }
                    Button { opened = .explanation } label: {
                        Label("Entender meu plano", systemImage: "text.bubble")
                    }.buttonStyle(ActionSurfaceStyle())
                } else if let plan {
                    PlanEvolutionView(report: report, baseline: portfolio.journeyState.baselines.max { $0.date < $1.date }, plan: plan,
                                      family: portfolio.family, hidden: store.hideValues)
                    Button { opened = .review } label: {
                        Label("Revisar o mês · real x previsto", systemImage: "checkmark.calendar")
                    }.buttonStyle(ActionSurfaceStyle())
                }
                PrimaryButton(title: "Simular mudanças", icon: "slider.horizontal.3") { opened = .simulation }
            } else if store.isCalculatingStrategicPlan {
                ProgressView("Calculando seu plano…").frame(maxWidth: .infinity, minHeight: 120)
            } else if plan?.confirmed == true {
                ContentUnavailableView("Confira os dados do plano", systemImage: "target",
                                       description: Text("Revise as premissas, os dados dos participantes e os valores dos investimentos incluídos."))
            } else {
                ContentUnavailableView("Seu plano começa aqui", systemImage: "target",
                                       description: Text("Defina quanto quer receber por mês, quando quer começar e quanto consegue investir."))
            }

            NavigationLink(value: JourneyRoute.futureIncome) {
                Label("Simular renda futura", systemImage: "chart.bar.xaxis")
            }.buttonStyle(ActionSurfaceStyle()).accessibilityIdentifier("open-future-income")
            NavigationLink(value: JourneyRoute.retirementReserve) {
                Label("Reserva de emergência", systemImage: "shield")
            }.buttonStyle(ActionSurfaceStyle())
            NavigationLink(value: JourneyRoute.retirementPayments) {
                Label("Programar títulos e cupons", systemImage: "calendar.badge.plus")
            }.buttonStyle(ActionSurfaceStyle())

            Button { router.open(.planEditor) } label: {
                Label("Configurar meu plano", systemImage: "gearshape")
            }.buttonStyle(ActionSurfaceStyle())
            if section != .budget {
                Button("Comparar cenários") { router.open(.scenarios) }.buttonStyle(ActionSurfaceStyle())
                Button("Aportes e retiradas confirmados") { router.open(.contributions) }.buttonStyle(ActionSurfaceStyle())
            }
        }
        .navigationTitle("Meu plano").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $opened) { detail in
            NavigationStack {
                if let report {
                    Group {
                        switch detail {
                        case .calculation: PlanCalculationView(report: report, portfolio: portfolio, hidden: store.hideValues)
                        case .simulation: PlanSimulationView(base: report, portfolio: portfolio)
                        case .review: PlanReviewView(report: report)
                        case .explanation: PlanExplanationView(report: report, hidden: store.hideValues)
                        }
                    }.toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { opened = nil } } }
                }
            }
            .id(workspace)
        }
    }
}

func buildStrategicPlan(_ portfolio: Portfolio, scenario: PlanScenario = .init(),
                        now: Date, estimateDate: Bool = true,
                        retirement: RetirementSettings = .init()) async -> StrategicPlanReport? {
    let task = Task.detached(priority: .userInitiated) {
        StrategicPlanEngine.project(portfolio, scenario: scenario, now: now, estimateDate: estimateDate, retirement: retirement)
    }
    return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
}

struct PlanAmountRow: View {
    let title: String
    let value: Decimal
    let hidden: Bool
    var emphasized = false
    var identifier = ""

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title).fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                amount.fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                amount
            }
        }.font(.subheadline).foregroundStyle(emphasized ? Theme.amber : Theme.ink)
    }

    private var amount: some View {
        Text(FinancialFormat.money(value)).fontWeight(.semibold).monospacedDigit()
            .moneyPrivacy(hidden).accessibilityIdentifier(identifier)
    }
}

func planMonthTitle(_ date: Date) -> String {
    let calendar = JourneyEngine.calendar
    return date.formatted(Date.FormatStyle(locale: FinancialFormat.brazil, calendar: calendar,
                                           timeZone: calendar.timeZone).month(.wide).year())
}
