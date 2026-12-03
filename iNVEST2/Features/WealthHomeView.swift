import SwiftUI
import Charts
import InvestCore

struct WealthHomeView: View {
    @Environment(InvestStore.self) private var store
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var editor: Editor?

    private enum Editor: String, Identifiable {
        case property = "Imóvel"
        case debt = "Dívida"
        var id: String { rawValue }
    }

    var body: some View {
        Screen {
            WealthBalanceCard(title: store.netWorthTitle, wealth: store.journey?.wealth,
                              hidden: store.hideValues) { store.hideValues.toggle() }
            let actions = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            actions {
                NavigationLink { PortfolioView() } label: {
                    shortcut("Carteira de investimentos", icon: "briefcase")
                }.buttonStyle(ActionSurfaceStyle())
                NavigationLink { WealthEvolutionView() } label: {
                    shortcut("Evolução e indicadores", icon: "chart.line.uptrend.xyaxis")
                }.buttonStyle(ActionSurfaceStyle())
            }
            NavigationLink { FinancialReportView(scope: store.familyScope) } label: {
                shortcut("Exportar relatório em PDF", icon: "doc.richtext")
            }.buttonStyle(ActionSurfaceStyle())
                .accessibilityIdentifier("wealth-export-pdf")
            NavigationLink(value: JourneyRoute.portfolioCoverage) {
                shortcut("Cobertura e exposição da carteira", icon: "checkmark.shield")
            }.buttonStyle(ActionSurfaceStyle())
            if let breakdown = store.wealthComposition {
                WealthCompositionCard(breakdown: breakdown, hidden: store.hideValues)
            }
            if let dashboard = store.journey {
                incomeSummary(dashboard)
            }
            propertySection
            debtSection
            NavigationLink(value: JourneyRoute.importHistory) {
                shortcut("Importações e reversões", icon: "clock.arrow.circlepath")
            }.buttonStyle(ActionSurfaceStyle())
        }
        .navigationTitle("Patrimônio")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editor) { route in NavigationStack { WealthEntryEditor(kind: route.rawValue) } }
    }

    private func shortcut(_ title: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).accessibilityHidden(true)
            Text(title).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func incomeSummary(_ dashboard: JourneyDashboard) -> some View {
        let passive = dashboard.passive
        let gross = dashboard.wealth.knownGross
        let remaining = gross - passive.productiveValue
        return Card {
            SectionHeading(title: "Patrimônio e renda", caption: "Como seus bens contribuem para a renda recorrente")
            WealthLink(title: "Bens geradores de renda", icon: "banknote", route: .incomeAssets,
                       amount: FinancialFormat.money(passive.productiveValue),
                       detail: gross > 0 ? weightLabel(passive.productiveValue / gross) : nil, hidden: store.hideValues)
            WealthLink(title: "Demais bens e titularidade", icon: "square.stack.3d.up", route: .otherAssets,
                       amount: FinancialFormat.money(remaining),
                       detail: gross > 0 ? weightLabel(remaining / gross) : nil, hidden: store.hideValues)
            LabeledContent("Renda recorrente estimada") {
                Text(passive.hasKnownIncome ? FinancialFormat.money(passive.monthlyGross) + " / mês" : "A conferir")
                    .fontWeight(.semibold).moneyPrivacy(store.hideValues)
            }.font(.subheadline)
            Text("\(passive.isPartial ? "Estimativa parcial · " : "")Proventos, aluguéis e outras rendas recorrentes, antes dos custos. Os percentuais usam ativos avaliados e caixa confirmado.")
                .font(.caption).foregroundStyle(Theme.muted)
            NavigationLink(value: JourneyRoute.classification) {
                shortcut("Finalidades e capital do plano", icon: "target")
            }.buttonStyle(ActionSurfaceStyle())
        }
    }

    private func weightLabel(_ ratio: Decimal) -> String {
        FinancialFormat.number(ratio * 100, digits: 1) + "% do total bruto conhecido"
    }

    private var propertySection: some View {
        Card {
            SectionHeading(title: "Imóveis e lotes", caption: nil)
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(store.portfolio.wealthState.properties) { property in
                    NavigationLink { WealthEntryEditor(kind: "Imóvel", property: property) } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(property.name)
                            FamilyOwnerCaption(key: "property:" + property.id.uuidString)
                            Text("\(property.purpose) · \(property.asOf.formatted(date: .numeric, time: .omitted))")
                                .font(.caption)
                            Text(FinancialFormat.money(property.ownedValue)).font(.caption).moneyPrivacy(store.hideValues)
                        }
                    }.buttonStyle(ActionSurfaceStyle())
                }
            }
            Button { editor = .property } label: { shortcut("Adicionar imóvel ou lote", icon: "plus.circle") }
                .buttonStyle(ActionSurfaceStyle())
        }
    }

    private var debtSection: some View {
        Card {
            SectionHeading(title: "Dívidas", caption: "O saldo informado é abatido do patrimônio. Juros e amortizações futuros ficam fora desse total.")
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(store.portfolio.wealthState.liabilities) { debt in
                    NavigationLink { WealthEntryEditor(kind: "Dívida", liability: debt) } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(debt.name)
                            Text(debt.asOf.formatted(date: .numeric, time: .omitted)).font(.caption)
                            Text(FinancialFormat.money(debt.balance)).font(.caption).moneyPrivacy(store.hideValues)
                        }
                    }.buttonStyle(ActionSurfaceStyle())
                }
            }
            Button { editor = .debt } label: { shortcut("Declarar saldo devedor", icon: "plus.circle") }
                .buttonStyle(ActionSurfaceStyle())
        }
    }
}

private struct WealthBalanceCard: View {
    let title: String
    let wealth: WealthSummary?
    let hidden: Bool
    let togglePrivacy: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Label(title, systemImage: "chart.pie").font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                Button(action: togglePrivacy) { Image(systemName: hidden ? "eye.slash" : "eye") }
                    .buttonStyle(CompactIconButtonStyle())
                    .accessibilityLabel(hidden ? "Mostrar valores" : "Ocultar valores")
                    .accessibilityIdentifier("wealth-privacy-button")
            }
            Text(balanceTitle)
                .font(.system(.largeTitle, design: .rounded).bold()).monospacedDigit()
                .minimumScaleFactor(0.6).lineLimit(1).moneyPrivacy(hidden)
                .accessibilityIdentifier("wealth-net-worth")
            if let wealth {
                Text(wealth.isPartial ? "Total parcial · confira as avaliações e o caixa" : "Investimentos + imóveis + caixa − dívidas")
                    .font(.caption).foregroundStyle(.white.opacity(0.86))
                Divider().overlay(.white.opacity(0.28))
                let investments = wealth.assets.filter { $0.isFinancial && !$0.isCash }
                let properties = wealth.assets.filter { !$0.isFinancial }
                let cash = wealth.assets.filter(\.isCash)
                let columns = Array(repeating: GridItem(.flexible(), alignment: .leading), count: textSize.isAccessibilitySize ? 1 : 2)
                LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                    balancePart("Investimentos", value: knownValue(investments))
                    balancePart("Imóveis e lotes", value: knownValue(properties))
                    balancePart("Caixa confirmado", value: cash.isEmpty ? nil : knownValue(cash))
                    balancePart("Dívidas a descontar", value: wealth.debt)
                }
                if let dates = valuationDates(wealth) {
                    Text(dates)
                        .font(.caption2).foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white).background(Theme.hero, in: RoundedRectangle(cornerRadius: 26))
    }

    private var balanceTitle: String {
        guard let wealth else { return "Calculando…" }
        if wealth.isPartial, wealth.debt == 0, !wealth.assets.contains(where: { $0.value != nil }) {
            return "A conferir"
        }
        return FinancialFormat.money(wealth.knownNet)
    }

    private func valuationDates(_ wealth: WealthSummary) -> String? {
        let dates = wealth.assets.compactMap(\.asOf)
        guard let first = dates.min(), let last = dates.max() else { return nil }
        let start = first.formatted(date: .numeric, time: .omitted)
        if JourneyEngine.calendar.isDate(first, inSameDayAs: last) { return "Avaliações de \(start)" }
        let end = last.formatted(date: .numeric, time: .omitted)
        return "Avaliações de \(start) a \(end)"
    }

    private func knownValue(_ assets: [JourneyAsset]) -> Decimal? {
        let values = assets.compactMap(\.value)
        return values.isEmpty && !assets.isEmpty ? nil : values.reduce(0, +)
    }

    private func balancePart(_ label: String, value: Decimal?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(.white.opacity(0.86))
            Text(value.map(FinancialFormat.money) ?? "A conferir")
                .font(.subheadline.weight(.semibold)).monospacedDigit().minimumScaleFactor(0.7).lineLimit(1)
                .moneyPrivacy(hidden)
        }
    }
}

private struct WealthCompositionCard: View {
    let breakdown: IncomeAssetBreakdown
    let hidden: Bool

    var body: some View {
        let groups = breakdown.groups.sorted { $0.knownValue > $1.knownValue }
        let valued = groups.filter { $0.knownValue > 0 }
        Card {
            SectionHeading(title: "Composição por tipo", caption: "Ativos avaliados, sem caixa e antes das dívidas.")
            if groups.isEmpty {
                Text("Importe suas posições ou adicione um imóvel para ver a composição.")
                    .font(.subheadline).foregroundStyle(Theme.muted)
            } else if !hidden && !valued.isEmpty {
                Chart(valued) { group in
                    SectorMark(angle: .value("Valor avaliado", FinancialFormat.double(group.knownValue)),
                               innerRadius: .ratio(0.72), angularInset: valued.count > 1 ? 1.5 : 0)
                        .cornerRadius(3).foregroundStyle(Theme.incomeColor(group.kind))
                }
                .chartLegend(.hidden).frame(height: 148)
                .chartBackground { _ in
                    VStack(spacing: 4) {
                        Text("Valor avaliado").font(.caption).foregroundStyle(Theme.muted)
                        Text(FinancialFormat.money(breakdown.knownValue)).font(.subheadline.bold())
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
                    }.multilineTextAlignment(.center).frame(width: 100)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Valor avaliado dos ativos")
                .accessibilityValue(FinancialFormat.money(breakdown.knownValue))
            }
            if breakdown.unvaluedCount > 0 {
                Label("Composição parcial · há bens sem avaliação", systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(Theme.amber)
            }
            ForEach(groups) { group in
                WealthLink(title: group.kind.title, icon: group.kind.icon, route: .assetKind(group.kind),
                           amount: group.hasKnownValue ? FinancialFormat.money(group.knownValue) : "Sem avaliação",
                           detail: breakdown.valueShare(group).map { FinancialFormat.number($0, digits: 1) + "%" },
                           hidden: hidden, accent: Theme.incomeColor(group.kind))
                    .accessibilityIdentifier("wealth-kind-" + group.kind.rawValue)
            }
        }
    }
}

private struct WealthLink: View {
    let title: String
    let icon: String
    let route: JourneyRoute
    let amount: String
    let detail: String?
    let hidden: Bool
    var accent = Theme.blue

    var body: some View {
        NavigationLink(value: route) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: icon).foregroundStyle(accent).frame(width: 22).accessibilityHidden(true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        titleText.fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 8)
                        values(alignment: .trailing).fixedSize(horizontal: true, vertical: false)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        titleText
                        values(alignment: .leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.muted).accessibilityHidden(true)
            }
            .frame(minHeight: 44).padding(.horizontal, 10).padding(.vertical, 4)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border) }
            .contentShape(RoundedRectangle(cornerRadius: 12))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue(hidden ? "Valores ocultos" : [amount, detail].compactMap { $0 }.joined(separator: ", "))
        }.buttonStyle(.plain)
    }

    private var titleText: some View { Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink) }

    private func values(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 3) {
            Text(amount).font(.subheadline.bold()).foregroundStyle(Theme.ink)
            if let detail { Text(detail).font(.caption).foregroundStyle(Theme.muted) }
        }.moneyPrivacy(hidden)
    }
}
