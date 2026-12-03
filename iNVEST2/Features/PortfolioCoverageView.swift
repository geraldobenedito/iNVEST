import InvestCore
import SwiftUI

struct PortfolioCoverageView: View {
    @Environment(InvestStore.self) private var store
    @State private var pattern: PaymentPattern?

    var body: some View {
        Screen {
            PageHeading(eyebrow: "Carteira", title: "De onde vêm os seus dados",
                        subtitle: "Confira as posições, o período das movimentações e as informações que faltam.")
            if let insights = store.incomeInsights {
                Card {
                    SectionHeading(title: "Contas e avaliações", caption: store.selectedPersonName)
                    if insights.accounts.isEmpty { Text("Nenhuma posição registrada.").font(.subheadline) }
                    ForEach(insights.accounts) { account in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(account.name).font(.headline)
                            Text("\(account.source) · \(account.count) posições · \(account.missing) sem avaliação")
                            Text(date(account.earliest) + " a " + date(account.latest))
                            if account.earliest < (JourneyEngine.calendar.date(byAdding: .day, value: -7, to: Date()) ?? Date()) {
                                Label("Há avaliações com mais de 7 dias", systemImage: "clock")
                            }
                        }.font(.caption)
                    }
                    if let first = insights.firstMovement, let last = insights.lastMovement {
                        Text("Movimentações registradas de \(date(first)) a \(date(last)).")
                            .font(.subheadline)
                    } else { Text("Ainda não há movimentações registradas nesta visão.").font(.subheadline) }
                    NavigationLink(value: JourneyRoute.coverage) {
                        Label("Conferir períodos de recebimentos", systemImage: "checkmark.shield")
                    }.buttonStyle(ActionSurfaceStyle())
                }
                Card {
                    SectionHeading(title: "Como os investimentos pagam", caption: "Sugestões pelo tipo informado no extrato")
                    ForEach(PaymentPattern.allCases) { item in
                        if let holdings = insights.payments[item] {
                            Button {
                                pattern = pattern == item ? nil : item
                            } label: {
                                Label("\(item.title) · \(holdings.count) posições",
                                      systemImage: pattern == item ? "chevron.down" : "chevron.right")
                            }.buttonStyle(ActionSurfaceStyle())
                            if pattern == item {
                                LazyVStack(alignment: .leading, spacing: 6) {
                                    ForEach(holdings) { holding in
                                        NavigationLink { PositionDetail(positionID: holding.id) } label: {
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(holding.name).font(.subheadline.weight(.semibold))
                                                Text(holding.institution).font(.caption).foregroundStyle(Theme.muted)
                                            }
                                            .frame(minHeight: 44)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    NavigationLink(value: JourneyRoute.classification) {
                        Label("Revisar o papel dos ativos no plano", systemImage: "checkmark.shield")
                    }.buttonStyle(ActionSurfaceStyle())
                    NavigationLink(value: JourneyRoute.retirementPayments) {
                        Label("Programar títulos e revisar pagamentos", systemImage: "calendar")
                    }.buttonStyle(ActionSurfaceStyle())
                }
                ExposureOverview(insights: insights)
            } else { ProgressView("Conferindo dados…") }
        }
        .navigationTitle("Cobertura da carteira").navigationBarTitleDisplayMode(.inline)
    }

    private func date(_ value: Date) -> String { value.formatted(date: .numeric, time: .omitted) }
}

struct ExposureOverview: View {
    @Environment(InvestStore.self) private var store
    let insights: PortfolioIncomeInsights

    var body: some View {
        Card {
            SectionHeading(title: "Exposição e diversificação",
                           caption: "Participação sobre posições financeiras avaliadas")
            ForEach(insights.exposure) { row in
                VStack(alignment: .leading, spacing: 6) {
                    PlanAmountRow(title: row.id.title, value: row.amount, hidden: store.hideValues)
                    if insights.amountKnown > 0 && !store.hideValues {
                        let share = row.amount / insights.amountKnown
                        ProgressView(value: min(1, max(0, FinancialFormat.double(share)))).tint(Theme.blue)
                            .accessibilityLabel(row.id.title)
                        Text(FinancialFormat.number(share * 100, digits: 1) + "% do valor conhecido")
                            .font(.caption).foregroundStyle(Theme.muted)
                    }
                    if row.missing > 0 { Text("\(row.missing) sem avaliação").font(.caption) }
                }
            }
            Text("Exposição econômica e moeda do extrato são informações distintas. Veja a custódia e os dados disponíveis no detalhe da posição.")
                .font(.caption).foregroundStyle(Theme.muted)
            NavigationLink(value: JourneyRoute.futureIncome) {
                Label("Simular outra distribuição", systemImage: "chart.bar.xaxis")
            }.buttonStyle(ActionSurfaceStyle())
        }
    }
}
