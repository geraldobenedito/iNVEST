import SwiftUI
import InvestCore

struct StrategicPlanSummary: View {
    let report: StrategicPlanReport
    let isFamily: Bool
    let hidden: Bool
    let showCalculation: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Label(isFamily ? "Meta de renda da família" : "Minha meta de renda", systemImage: "target")
                .font(.subheadline.weight(.medium))
            Text(FinancialFormat.money(report.incomeGoal) + " por mês")
                .font(.system(.largeTitle, design: .rounded).bold()).monospacedDigit().moneyPrivacy(hidden)
            Label(planMonthTitle(report.goalDate), systemImage: "calendar").font(.subheadline)
            Divider().overlay(.white.opacity(0.3))
            if !report.issues.isEmpty {
                Label("Dados a conferir", systemImage: "exclamationmark.circle").font(.headline)
                Text("A projeção usa os dados conhecidos. Revise os registros para confiar no diagnóstico.")
            } else if report.firstShortfall != nil {
                Label("Precisa de ajuste", systemImage: "exclamationmark.circle").font(.headline)
                Text("Pelas premissas atuais, a renda planejada fica sem cobertura em parte do período.")
            } else {
                Label("No caminho", systemImage: "checkmark.circle").font(.headline)
                Text("Pelas premissas atuais, o plano cobre a renda desejada até o fim do período.")
            }
        }.font(.subheadline)
            .frame(maxWidth: .infinity, alignment: .leading).padding(20)
            .foregroundStyle(.white).background(Theme.hero, in: RoundedRectangle(cornerRadius: 26))

        Card {
            SectionHeading(title: "O que fazer neste mês", caption: planMonthTitle(report.referenceDate))
            PlanAmountRow(title: "Aporte planejado", value: report.plannedMonthly, hidden: hidden)
            PlanAmountRow(title: "Aportes líquidos confirmados", value: report.confirmedThisMonth, hidden: hidden)
            PlanAmountRow(title: "Falta registrar ou aportar", value: report.remainingThisMonth, hidden: hidden,
                          emphasized: report.remainingThisMonth > 0, identifier: "plan-current-month-gap")
        }

        Card {
            SectionHeading(title: "Como chegar à meta", caption: "Simulação em reais de hoje")
            if let target = report.goalPeriod {
                PlanAmountRow(title: "Capital disponível na data", value: Decimal(target.available), hidden: hidden)
                if let required = report.requiredAtGoal {
                    PlanAmountRow(title: "Capital necessário na data", value: Decimal(required), hidden: hidden,
                                  identifier: "goal-required")
                    if required > 0 {
                        ProgressView(value: min(1, target.available / required)).tint(Theme.blue).moneyPrivacy(hidden)
                            .accessibilityLabel("Capital disponível em relação ao necessário")
                    }
                }
                if let gap = report.gapAtGoal, gap > 0 {
                    PlanAmountRow(title: "Quanto faltaria nessa data", value: Decimal(gap), hidden: hidden, emphasized: true)
                }
                PlanAmountRow(title: "Renda recorrente estimada por mês na data", value: Decimal(target.recurringIncome), hidden: hidden)
            }
            Divider()
            if let extra = report.additionalMonthly, extra > 0 {
                PlanAmountRow(title: "Aporte extra que falta por mês", value: Decimal(extra), hidden: hidden,
                              emphasized: true, identifier: "plan-monthly-shortfall")
                PlanAmountRow(title: "Aporte mensal total estimado", value: report.plannedMonthly + Decimal(extra), hidden: hidden)
                Text("O aporte extra simulado vai até a data da meta. O calendário de cada participante continua valendo.")
                    .font(.caption).foregroundStyle(Theme.muted)
            } else if report.firstShortfall != nil {
                Text("Teste uma nova data, uma mudança nos bens ou uma meta de renda diferente.")
                    .font(.subheadline)
            }
            if let first = report.firstShortfall {
                Label("Primeiro mês sem cobertura · " + planMonthTitle(first), systemImage: "exclamationmark.circle")
                    .font(.subheadline).foregroundStyle(Theme.amber)
                if isFamily, first < report.goalDate {
                    Text("A meta familiar usa a última data individual. A renda planejada pode começar antes, na data de outro participante.")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
            }
            if let date = report.firstViableDate, date > report.goalDate {
                Label("Mantendo o aporte, primeira data viável estimada · " + planMonthTitle(date), systemImage: "calendar")
                    .font(.subheadline)
            }
            Button(action: showCalculation) {
                Label("Ver a conta", systemImage: "list.bullet.rectangle")
            }.buttonStyle(ActionSurfaceStyle())
        }
    }
}

struct PlanCalculationView: View {
    @Environment(InvestStore.self) private var store
    let report: StrategicPlanReport
    let portfolio: Portfolio
    let hidden: Bool

    private let groups: [PlanAsset.Group] = [.available, .locked, .property, .outside, .debt]

    var body: some View {
        List {
            if let today = report.periods.first {
                Section("Como o patrimônio entra no plano") {
                    PlanAmountRow(title: "Patrimônio líquido conhecido hoje", value: Decimal(today.openingWealth), hidden: hidden)
                    PlanAmountRow(title: "Capital disponível hoje", value: Decimal(today.available), hidden: hidden,
                                  identifier: "plan-available-now")
                    Text("O patrimônio reúne os bens e o caixa confirmado, descontadas as dívidas. O capital disponível reúne os recursos que sustentam o plano agora. O saldo das dívidas sem imóvel vinculado é reservado até o limite do capital disponível.")
                        .font(.footnote).foregroundStyle(Theme.muted)
                    Text("Recursos com vencimento continuam no patrimônio. Entram na primeira abertura mensal após o vencimento cadastrado. Renda imobiliária entra como fluxo. Para transformar um imóvel em capital no cenário, simule a venda.")
                        .font(.footnote).foregroundStyle(Theme.muted)
                }
            }
            ForEach(groups, id: \.self) { group in
                let assets = report.assets.filter { $0.group == group }
                if !assets.isEmpty {
                    Section(group.title) {
                        PlanAmountRow(title: "Valor conhecido do grupo", value: assets.compactMap(\.value).reduce(0, +), hidden: hidden)
                        ForEach(assets) { asset in assetRow(asset) }
                    }
                }
            }
            if !report.issues.isEmpty {
                Section("Dados a conferir") {
                    ForEach(report.issues, id: \.self) { issue in Text(issue).font(.subheadline) }
                    NavigationLink("Revisar finalidades dos bens") { AssetPurposeView() }
                }
            }
        }.navigationTitle("Ver a conta").navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func assetRow(_ asset: PlanAsset) -> some View {
        if asset.id.hasPrefix("position:") {
            NavigationLink { PositionDetail(positionID: String(asset.id.dropFirst("position:".count)), showOriginalPosition: true) } label: { assetLabel(asset) }
        } else if store.familyScope == .family, asset.id.hasPrefix("property:"),
                  let property = portfolio.wealthState.properties.first(where: { "property:" + $0.id.uuidString == asset.id }) {
            NavigationLink { WealthEntryEditor(kind: "Imóvel", property: property) } label: { assetLabel(asset) }
        } else if store.familyScope == .family, asset.id.hasPrefix("liability:"),
                  let debt = portfolio.wealthState.liabilities.first(where: { "liability:" + $0.id.uuidString == asset.id }) {
            NavigationLink { WealthEntryEditor(kind: "Dívida", liability: debt) } label: { assetLabel(asset) }
        } else {
            assetLabel(asset)
        }
    }

    private func assetLabel(_ asset: PlanAsset) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if let value = asset.value {
                PlanAmountRow(title: asset.name, value: value, hidden: hidden)
                if let included = asset.includedValue, included != value {
                    PlanAmountRow(title: "Parcela incluída", value: included, hidden: hidden)
                }
            } else {
                Text(asset.name).font(.subheadline.weight(.semibold))
                Text("Valor a conferir").font(.caption).foregroundStyle(Theme.amber)
            }
            if let date = asset.date {
                Text([date.formatted(date: .numeric, time: .omitted), asset.source].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            if asset.group == .locked {
                Text(asset.availability.map { "Vencimento em " + $0.formatted(date: .numeric, time: .omitted) } ?? "Disponibilidade a conferir")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
        }.frame(minHeight: 44)
    }
}

private extension PlanAsset.Group {
    var title: String {
        switch self {
        case .available: "Caixa e investimentos disponíveis"
        case .locked: "Investimentos com restrição de saque"
        case .property: "Imóveis e lotes acompanhados"
        case .outside: "Demais bens e participações"
        case .debt: "Dívidas declaradas"
        }
    }
}
