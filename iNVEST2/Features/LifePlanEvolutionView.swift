import SwiftUI
import Charts
import InvestCore

struct PlanEvolutionView: View {
    let report: StrategicPlanReport
    let baseline: PlanBaseline?
    let plan: LifePlan
    let family: FamilyMetadata?
    let hidden: Bool

    @State private var metric: StrategicChartMetric = .wealth
    @State private var selectedDate: Date?
    @State private var selectedMonth: Date?
    @State private var showMovements = false
    @State private var showFlow = false
    private let calendar = JourneyEngine.calendar

    var body: some View {
        let selected = selectedDate.flatMap { report.period(in: $0) } ?? report.goalPeriod ?? report.periods.first
        let year = selected.map { calendar.component(.year, from: $0.date) }
        let periods = report.periods.filter { calendar.component(.year, from: $0.date) == year }
        let monthly = selectedMonth.flatMap { day in periods.first { calendar.isDate($0.date, equalTo: day, toGranularity: .month) } } ?? selected
        Card {
            SectionHeading(title: "Patrimônio e renda no tempo", caption: "Projeção em reais de hoje")
            Menu {
                ForEach(StrategicChartMetric.allCases) { option in
                    Button { metric = option } label: {
                        if option == metric { Label(option.rawValue, systemImage: "checkmark") }
                        else { Text(option.rawValue) }
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "chart.xyaxis.line")
                    Text(metric.rawValue).font(.subheadline.weight(.semibold))
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold))
                }
                .padding(.horizontal, 12).frame(minHeight: 44)
                .foregroundStyle(Theme.blue).background(Theme.ice, in: RoundedRectangle(cornerRadius: 12))
            }
            .accessibilityLabel("O que mostrar no gráfico").accessibilityValue(metric.rawValue)
            .accessibilityIdentifier("plan-evolution-metric")
            if hidden {
                Label("Gráfico oculto", systemImage: "lock").font(.subheadline).foregroundStyle(Theme.muted)
            } else {
                StrategicPlanChart(report: report, metric: metric, selection: selected, pickedDate: $selectedDate)
                if metric == .income {
                    Text("A linha tracejada marca a meta. A série combina renda prevista e capacidade de saque pelo retorno, após os custos classificados.")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
            }
            if let shortfall = report.firstShortfall {
                Label("Primeiro mês sem cobertura · " + planMonthTitle(shortfall), systemImage: "exclamationmark.circle")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.amber)
            }
            if let first = report.periods.first, let goal = report.goalPeriod, let end = report.periods.last {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        shortcut("Hoje", first.date).fixedSize(horizontal: true, vertical: false)
                        shortcut("Na meta", goal.date).fixedSize(horizontal: true, vertical: false)
                        shortcut("Fim do plano", end.date).fixedSize(horizontal: true, vertical: false)
                    }
                    VStack {
                        shortcut("Hoje", first.date)
                        shortcut("Na meta", goal.date)
                        shortcut("Fim do plano", end.date)
                    }
                }
            }
        }

        if let selected, let year, let monthly {
            Card {
                SectionHeading(title: "Detalhe por ano", caption: "Posição na data escolhida e movimentos do ano")
                Menu {
                    ForEach(annualOptions()) { period in
                        let label = String(calendar.component(.year, from: period.date))
                        Button(label) { selectedDate = period.date; selectedMonth = nil }
                    }
                } label: {
                    Label(planMonthTitle(selected.date), systemImage: "calendar")
                        .frame(minHeight: 44).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12).background(Theme.ice, in: RoundedRectangle(cornerRadius: 12))
                }.tint(Theme.blue).accessibilityLabel("Escolher ano").accessibilityValue(String(year))
                    .accessibilityIdentifier("plan-year-picker")
                let showClosing = selected.date == report.periods.last?.date
                let showToday = selected.date == report.periods.first?.date && !showClosing
                PlanAmountRow(title: "Patrimônio líquido", value: Decimal(
                    showClosing ? selected.closingWealth : showToday ? selected.openingWealth : selected.netWorth),
                              hidden: hidden)
                PlanAmountRow(title: "Capital disponível", value: Decimal(showClosing ? selected.closingAvailable : selected.available),
                              hidden: hidden, identifier: "plan-year-capital")
                PlanAmountRow(title: "Renda recorrente estimada por mês", value: Decimal(selected.recurringIncome),
                              hidden: hidden, identifier: "plan-year-income")
                Divider()
                ages(on: selected.date)
                if let first = periods.first, let last = periods.last {
                    DisclosureGroup("Como o patrimônio mudou em " + String(year), isExpanded: $showMovements) {
                        annualBalance(periods, first: first, last: last)
                    }.font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                }
            }
            Card {
                SectionHeading(title: "De onde sai o dinheiro no mês", caption: nil)
                Picker("Mês em análise", selection: Binding(get: { monthly.date }, set: { selectedMonth = $0 })) {
                    ForEach(periods) { Text(planMonthTitle($0.date)).tag($0.date) }
                }.pickerStyle(.menu)
                PlanAmountRow(title: "Renda recorrente mensal estimada", value: Decimal(monthly.recurringIncome), hidden: hidden)
                if monthly.uncovered > 0.01 {
                    PlanAmountRow(title: "Valor que fica sem cobertura", value: Decimal(monthly.uncovered), hidden: hidden, emphasized: true)
                }
                DisclosureGroup("Ver fontes, custos e uso de capital", isExpanded: $showFlow) {
                    VStack(alignment: .leading, spacing: 10) {
                        flowDetails(monthly)
                    }.padding(.top, 10)
                }.font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                if !monthly.events.isEmpty {
                    ForEach(Array(monthly.events.enumerated()), id: \.offset) { _, event in
                        Label(event, systemImage: "calendar").font(.subheadline).foregroundStyle(Theme.muted)
                    }
                }
            }
        }

        Card {
            DisclosureGroup("Premissas da evolução") {
                Text("Os investimentos evoluem pelo retorno real do plano. Os imóveis, demais bens e o saldo das dívidas ficam constantes em reais de hoje até uma mudança simulada. O dinheiro recorrente que sobra é reinvestido.")
                    .font(.footnote).foregroundStyle(Theme.muted).padding(.top, 8)
            }.font(.subheadline.weight(.semibold)).frame(minHeight: 44)
        }
        if let baseline {
            Card {
                DisclosureGroup("Referência de capital financeiro") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Referência salva em " + baseline.date.formatted(date: .numeric, time: .omitted) + ".")
                        PlanAmountRow(title: "Capital financeiro da referência", value: Decimal(baseline.referenceCapital), hidden: hidden)
                        Text("A referência anterior media apenas o capital financeiro com as regras da época. O acompanhamento mensal usa uma base própria de patrimônio líquido.")
                    }.font(.caption).foregroundStyle(Theme.muted).padding(.top, 8)
                }.font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }
        }
    }

    private func annualOptions() -> [PlanPeriod] {
        let yearGroups = Dictionary(grouping: report.periods) { calendar.component(.year, from: $0.date) }
        return yearGroups.keys.sorted().compactMap { yearGroups[$0]?.last }
    }

    private func shortcut(_ title: String, _ date: Date) -> some View {
        Button(title) { selectedMonth = nil; selectedDate = date }.buttonStyle(ActionSurfaceStyle())
    }

    private func annualBalance(_ periods: [PlanPeriod], first: PlanPeriod, last: PlanPeriod) -> some View {
        func sum(_ key: KeyPath<PlanPeriod, Double>) -> Decimal {
            Decimal(periods.reduce(0) { $0 + $1[keyPath: key] })
        }
        return VStack(alignment: .leading, spacing: 10) {
            PlanAmountRow(title: "Patrimônio no início do período", value: Decimal(first.openingWealth), hidden: hidden)
            PlanAmountRow(title: "Aportes", value: sum(\.contributions), hidden: hidden)
            PlanAmountRow(title: "Crescimento real dos investimentos", value: sum(\.growth), hidden: hidden)
            PlanAmountRow(title: "Aluguéis, previdência e outras entradas", value: sum(\.rent) + sum(\.pension) + sum(\.otherIncome), hidden: hidden)
            PlanAmountRow(title: "Apoio familiar usado", value: sum(\.support), hidden: hidden)
            PlanAmountRow(title: "Despesas e custos cobertos", value: -sum(\.fundedSpending), hidden: hidden)
            if periods.contains(where: { $0.conversionEffect != 0 }) {
                PlanAmountRow(title: "Efeito líquido de vendas, resgates e pagamentos", value: sum(\.conversionEffect), hidden: hidden)
            }
            Divider()
            PlanAmountRow(title: "Patrimônio no fim do período", value: Decimal(last.closingWealth), hidden: hidden)
        }.padding(.top, 10)
    }

    private func flowDetails(_ period: PlanPeriod) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            PlanAmountRow(title: "Capacidade de saque pelo retorno estimado", value: Decimal(period.financialIncome), hidden: hidden)
            if let scheduled = period.scheduledCash, scheduled > 0 {
                PlanAmountRow(title: "Pagamentos programados líquidos", value: Decimal(scheduled), hidden: hidden)
                if let principal = period.scheduledPrincipal, principal > 0 {
                    PlanAmountRow(title: "Parcelas ou resgates dentro desse total", value: Decimal(principal), hidden: hidden)
                }
            }
            PlanAmountRow(title: "Falta de cobertura no mês", value: Decimal(period.uncovered), hidden: hidden)

            PlanAmountRow(title: "Aluguéis", value: Decimal(period.rent), hidden: hidden)
            PlanAmountRow(title: "Renda da previdência", value: Decimal(period.pension), hidden: hidden)
            PlanAmountRow(title: "Outras receitas recorrentes", value: Decimal(period.otherIncome), hidden: hidden)
            PlanAmountRow(title: "Custos recorrentes", value: Decimal(period.costs), hidden: hidden)
            PlanAmountRow(title: "Apoio familiar usado", value: Decimal(period.support), hidden: hidden)
            PlanAmountRow(title: "Retirada do próprio capital", value: Decimal(period.principal), hidden: hidden)
            PlanAmountRow(title: "Valor liberado em vencimentos ou conversões", value: Decimal(period.conversions), hidden: hidden)
            if period.date == report.referenceDate {
                Text("A abertura é de hoje. Os fluxos simulados consideram o período restante deste mês.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
        }
    }

    @ViewBuilder private func ages(on date: Date) -> some View {
        let calendar = JourneyEngine.calendar
        let endOfMonth = calendar.dateInterval(of: .month, for: date)?.end.addingTimeInterval(-1) ?? date
        Text("Idades no fim desse mês").font(.subheadline.weight(.semibold))
        if let family {
            ForEach(family.people.filter { !$0.inactive }) { person in
                ageRow(person.name, id: person.id, birth: person.birthDate, at: endOfMonth)
            }
        } else {
            ageRow("Minha idade", id: "solo", birth: plan.birthDate, at: endOfMonth)
        }
        ForEach(plan.dependents) { dependent in
            ageRow(dependent.name.isEmpty ? "Dependente" : dependent.name, id: dependent.id.uuidString,
                   birth: dependent.birthDateConfirmed == false ? nil : dependent.birthDate, at: endOfMonth)
        }
    }

    private func ageRow(_ name: String, id: String, birth: Date?, at date: Date) -> some View {
        let age = birth.flatMap { $0 <= date ? JourneyEngine.calendar.dateComponents([.year], from: $0, to: date).year : nil }
        let label = age.map { $0 == 1 ? "1 ano" : "\($0) anos" } ?? "Nascimento a conferir"
        return LabeledContent(name, value: label).font(.subheadline)
            .accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityValue(label)
            .accessibilityIdentifier("plan-age-" + id)
    }
}

enum StrategicChartMetric: String, CaseIterable, Identifiable {
    case wealth = "Patrimônio líquido"
    case available = "Capital disponível"
    case income = "Renda mensal"

    var id: Self { self }
    func value(_ period: PlanPeriod, end: Date?) -> Double {
        switch self {
        case .wealth: period.date == end ? period.closingWealth : period.netWorth
        case .available: period.date == end ? period.closingAvailable : period.available
        case .income: period.recurringIncome
        }
    }
}

struct StrategicPlanChart: View {
    let report: StrategicPlanReport
    var comparison: StrategicPlanReport?
    let metric: StrategicChartMetric
    var selection: PlanPeriod?
    @Binding var pickedDate: Date?
    @ScaledMetric(relativeTo: .body) private var chartHeight = 220.0

    var body: some View {
        let shortfall = report.firstShortfall
        Chart {
            if metric == .income && comparison == nil {
                RuleMark(y: .value("Meta mensal", FinancialFormat.double(report.incomeGoal)))
                    .foregroundStyle(Theme.muted).lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))
            }
            if let comparison {
                ForEach(points(comparison)) { point in
                    LineMark(x: .value("Data", point.date), y: .value(metric.rawValue, metric.value(point, end: comparison.periods.last?.date)),
                             series: .value("Cenário", "Atual"))
                        .foregroundStyle(Theme.muted)
                        .lineStyle(StrokeStyle(lineWidth: 1.8, dash: [5, 4]))
                }
            }
            ForEach(points(report)) { point in
                LineMark(x: .value("Data", point.date), y: .value(metric.rawValue, metric.value(point, end: report.periods.last?.date)),
                         series: .value("Cenário", "Projeção"))
                    .foregroundStyle(Theme.blue).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                if !point.events.isEmpty || point.date == shortfall {
                    PointMark(x: .value("Data", point.date), y: .value(metric.rawValue, metric.value(point, end: report.periods.last?.date)))
                        .foregroundStyle(point.uncovered > 0.01 ? Theme.amber : Theme.blue).symbolSize(18)
                }
            }
            if let selection {
                RuleMark(x: .value("Mês selecionado", selection.date)).foregroundStyle(Theme.blue.opacity(0.28))
                PointMark(x: .value("Data", selection.date), y: .value(metric.rawValue, metric.value(selection, end: report.periods.last?.date)))
                    .foregroundStyle(Theme.blue).symbolSize(55)
            }
        }
        .chartXSelection(value: $pickedDate)
        .chartYScale(domain: .automatic(includesZero: true))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) {
                AxisGridLine()
                AxisValueLabel(format: .dateTime.year())
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(number, format: .number.notation(.compactName).locale(FinancialFormat.brazil)).font(.caption2)
                    }
                }
            }
        }
        .frame(height: chartHeight).accessibilityIdentifier("plan-evolution-chart")
    }

    private func points(_ source: StrategicPlanReport) -> [PlanPeriod] {
        let step = max(1, source.periods.count / 120)
        let shortfall = source.firstShortfall
        return source.periods.enumerated().compactMap { index, row in
            index % step == 0 || index == source.periods.count - 1 || row.date == shortfall
                || row.date == selection?.date || !row.events.isEmpty ? row : nil
        }
    }
}
