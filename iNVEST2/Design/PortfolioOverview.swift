import SwiftUI
import Charts
import InvestCore

struct PortfolioOverview: View {
    var portfolio: Portfolio
    var hideValues: Bool
    var onTogglePrivacy: () -> Void
    var netWorthTitle: String? = nil
    var wealth: WealthSummary? = nil
    var wealthHistory: WealthHistoryStore.Result? = nil
    var isLoadingWealthHistory = false
    var importPoints: [PortfolioTimeline.ImportPoint] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var period: PortfolioPeriod = .all
    @State private var historyType = HistoryType.netWorth

    private enum HistoryType: String, CaseIterable, Identifiable {
        case netWorth = "Patrimônio", investments = "Investimentos"
        var id: Self { self }
    }

    private var investmentsTotal: String {
        if !portfolio.positions.isEmpty && portfolio.unpricedCount == portfolio.positions.count { return "Sem avaliação" }
        return FinancialFormat.money(portfolio.total)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label(netWorthTitle ?? "Investimentos financeiros", systemImage: "circle.grid.cross")
                    .font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.88))
                Spacer()
                Button(action: onTogglePrivacy) {
                    Image(systemName: hideValues ? "eye.slash" : "eye").frame(width: 44, height: 44)
                        .background(.white.opacity(0.10), in: Circle())
                }.accessibilityLabel(hideValues ? "Mostrar valores" : "Ocultar valores")
            }
            let total = netWorthTitle == nil ? investmentsTotal : wealth.map { FinancialFormat.money($0.knownNet) } ?? "Calculando…"
            Text(hideValues ? "••••••" : total)
                .font(.system(.largeTitle, design: .rounded).weight(.semibold)).monospacedDigit()
                .minimumScaleFactor(0.55).lineLimit(1).privacySensitive().accessibilityIdentifier("portfolio-current-total")
            if netWorthTitle != nil {
                Text("\(wealth?.isPartial == true ? "Total parcial · " : "")Ativos (incluindo imóveis) + caixa confirmado − dívidas")
                    .font(.caption).foregroundStyle(.white.opacity(0.85))
                history
                Divider().overlay(.white.opacity(0.25))
                VStack(alignment: .leading, spacing: 5) {
                    Text(portfolio.unpricedCount > 0 ? "Investimentos financeiros hoje · parcial" : "Investimentos financeiros hoje")
                        .font(.caption.weight(.semibold))
                    if !hideValues {
                        Text(investmentsTotal).font(.subheadline.weight(.semibold)).privacySensitive()
                            .accessibilityIdentifier("portfolio-financial-total")
                    }
                }
            } else if portfolio.unpricedCount > 0 {
                Text("Total parcial").font(.caption)
            }
            HStack(spacing: 6) {
                Image(systemName: "doc.text").foregroundStyle(Theme.cyan)
                Text(portfolio.lastPositionDate.map { "Data-base das posições: \($0.formatted(date: .numeric, time: .omitted))" } ?? "Posições informadas")
                Text("· \(portfolio.positions.count) \(portfolio.positions.count == 1 ? "posição" : "posições")")
            }.font(.caption2).foregroundStyle(.white.opacity(0.82))
            if let date = portfolio.positions.compactMap({ $0.appliedQuote?.date }).max() {
                Text("Inclui cotações brapi · última referência: \(date.formatted(date: .numeric, time: .shortened))")
                    .font(.caption2).foregroundStyle(.white.opacity(0.82))
            }
            if netWorthTitle == nil { history }
        }.padding(22).foregroundStyle(.white)
            .background(Theme.hero, in: RoundedRectangle(cornerRadius: 28))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: period)
    }

    @ViewBuilder private var history: some View {
        Divider().overlay(.white.opacity(0.25))
        if hideValues {
            Label("Histórico oculto", systemImage: "lock").font(.caption).foregroundStyle(.white.opacity(0.8))
        } else {
            let isNetWorth = netWorthTitle != nil && historyType == .netWorth
            Text(isNetWorth ? "Histórico do patrimônio líquido" : "Histórico dos investimentos")
                .font(.subheadline.weight(.semibold))
            if netWorthTitle != nil {
                Picker("Histórico exibido", selection: $historyType) {
                    ForEach(HistoryType.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                .colorScheme(.dark)
            }
            if isNetWorth && isLoadingWealthHistory && importPoints.isEmpty {
                ProgressView("Carregando histórico…").tint(.white)
            } else {
                let marks = isNetWorth ? importPoints : []
                let snapshots = isNetWorth ? PortfolioTimeline.combining(wealthHistory?.points ?? [], with: marks) : portfolio.history
                let points = PortfolioTimeline.points(snapshots, period: period)
                InvestmentTimeline(points: points, period: $period, isNetWorth: isNetWorth,
                                   hasPeriods: snapshots.count > 1, importPoints: marks)
                    .id(isNetWorth)
                if isNetWorth && wealthHistory?.storageIssue == true {
                    Text("Não foi possível acessar o histórico salvo neste aparelho.").font(.caption)
                }
            }
        }
    }
}

private struct InvestmentTimeline: View {
    let points: [ValuationSnapshot]
    @Binding var period: PortfolioPeriod
    let isNetWorth: Bool
    let hasPeriods: Bool
    let importPoints: [PortfolioTimeline.ImportPoint]
    @State private var selectedDate: Date?
    @State private var showAllImports = false

    private var domain: ClosedRange<Double> {
        let values = points.map { FinancialFormat.double($0.total) }
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let margin = max((high - low) * 0.18, max(abs(high) * 0.005, 1))
        return (low - margin)...(high + margin)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if points.count > 1 {
                timeline
            } else if let point = points.first {
                VStack(alignment: .leading, spacing: 6) {
                    Text(FinancialFormat.money(point.total)).font(.subheadline.bold())
                    Text("Registro de \(point.date.formatted(date: .numeric, time: .omitted))"
                         + (point.isPartial == true ? " · Valor parcial" : ""))
                    Text(hasPeriods ? "Só há um registro neste período. Selecione um intervalo maior."
                         : importPoints.isEmpty ? "A linha aparece quando houver registros em duas datas."
                         : "A linha aparece quando houver outro registro.")
                }
                .font(.caption).foregroundStyle(.white.opacity(0.9))
                .accessibilityIdentifier("portfolio-first-record")
            } else {
                Label(isNetWorth ? "Cadastre bens ou importe investimentos para começar o histórico."
                      : "Importe um extrato de posição para começar o histórico.", systemImage: "chart.xyaxis.line")
                    .font(.caption).foregroundStyle(.white.opacity(0.85)).padding(.vertical, 12)
            }
            if hasPeriods { periodPicker }
            if !importPoints.isEmpty { milestoneList }
            Text(isNetWorth
                 ? "Cada ponto usa os bens, o caixa confirmado e as dívidas conhecidos no momento do registro. Os círculos destacam importações."
                 : "Saldos financeiros dos extratos com cobertura da visão selecionada. Incluem o efeito de aportes e retiradas.")
                .font(.caption).foregroundStyle(.white.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }.onChange(of: period) { _, _ in
            selectedDate = nil
            showAllImports = false
        }
    }

    private var timeline: some View {
        let domain = domain
        let selection = selectedDate.flatMap { date in
            points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        }
        let first = points.first
        let last = points.last
        let isShortPeriod = if let first, let last { last.date.timeIntervalSince(first.date) < 75 * 86_400 } else { true }
        let oneDay = if let first, let last { MarketClient.brazilCalendar.isDate(first.date, inSameDayAs: last.date) } else { false }
        let withinMinutes = if let first, let last { last.date.timeIntervalSince(first.date) < 15 * 60 } else { false }
        let isPartial = (selection ?? last)?.isPartial == true
        let label = isNetWorth ? "Patrimônio líquido" : "Investimentos"
        let markers = Set(importPoints.map(\.id))
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text((selection.map { $0.date.formatted(date: .numeric, time: oneDay ? .standard : .omitted) }
                          ?? (isNetWorth ? "Patrimônio registrado" : "Saldos dos extratos")) + (isPartial ? " · Parcial" : ""))
                        .font(.caption2).foregroundStyle(.white.opacity(0.82))
                    if let selection { Text(FinancialFormat.money(selection.total)).font(.subheadline.weight(.semibold)) }
                    else if let last {
                        Text(FinancialFormat.money(last.total)).font(.subheadline.weight(.semibold))
                    }
                    if let selection, markers.contains(selection.id) {
                        Text(selection.source).font(.caption2).foregroundStyle(.white.opacity(0.85))
                    }
                }
                Spacer(minLength: 8)
                Text("\(points.count) registros").font(.caption2).foregroundStyle(.white.opacity(0.75))
            }
            Chart {
                ForEach(points) { point in
                    let value = FinancialFormat.double(point.total)
                    AreaMark(x: .value("Data", point.date), yStart: .value("Base", domain.lowerBound), yEnd: .value(label, value))
                        .foregroundStyle(LinearGradient(colors: [Theme.cyan.opacity(0.28), .clear], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Data", point.date), y: .value(label, value))
                        .foregroundStyle(Theme.cyan).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    if markers.contains(point.id) {
                        PointMark(x: .value("Data", point.date), y: .value(label, value))
                            .foregroundStyle(.white).symbolSize(40)
                    }
                }
                if let selection {
                    RuleMark(x: .value("Data", selection.date)).foregroundStyle(.white.opacity(0.35))
                    PointMark(x: .value("Data", selection.date), y: .value(label, FinancialFormat.double(selection.total)))
                        .foregroundStyle(.white).symbolSize(40)
                }
            }.frame(height: 144)
                .chartYScale(domain: domain)
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) {
                        AxisGridLine().foregroundStyle(.white.opacity(0.20))
                        AxisValueLabel(format: FloatingPointFormatStyle<Double>.number.notation(.compactName)
                            .locale(FinancialFormat.brazil))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 3)) {
                        if oneDay && withinMinutes {
                            AxisValueLabel(format: .dateTime.hour().minute().second()).foregroundStyle(.white.opacity(0.8))
                        } else if oneDay {
                            AxisValueLabel(format: .dateTime.hour().minute()).foregroundStyle(.white.opacity(0.8))
                        } else if isShortPeriod {
                            AxisValueLabel(format: .dateTime.day().month(.abbreviated)).foregroundStyle(.white.opacity(0.8))
                        } else {
                            AxisValueLabel(format: .dateTime.month(.abbreviated).year(.twoDigits)).foregroundStyle(.white.opacity(0.8))
                        }
                    }
                }.chartXSelection(value: $selectedDate).accessibilityIdentifier("portfolio-timeline")
            if let first, let last {
                Text(oneDay ? last.date.formatted(date: .numeric, time: .omitted)
                     : "\(first.date.formatted(date: .numeric, time: .omitted)) a \(last.date.formatted(date: .numeric, time: .omitted))")
                    .font(.caption2).foregroundStyle(.white.opacity(0.8))
            }
        }
    }

    private var milestoneList: some View {
        let markers = Dictionary(importPoints.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let visible = points.reversed().compactMap { markers[$0.id] }
        return VStack(alignment: .leading, spacing: 12) {
            if !visible.isEmpty {
                Text("Marcos de importação").font(.caption.bold())
                ForEach(visible.prefix(showAllImports ? visible.count : 3)) { item in
                    Button {
                        selectedDate = item.snapshot.date
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.snapshot.source).font(.subheadline.bold())
                            Text(FinancialFormat.money(item.snapshot.total)
                                 + (item.snapshot.isPartial == true ? " · Parcial" : "")).font(.caption.weight(.medium))
                            if let previous = item.previousAmount, previous != item.snapshot.total {
                                Text("Saldo conhecido antes da importação · " + FinancialFormat.money(previous))
                                    .font(.caption2)
                            }
                            Text(item.snapshot.date.formatted(date: .numeric, time: .standard))
                                .font(.caption2)
                            Text(item.filename).font(.caption2).lineLimit(2)
                            if let date = item.statementDate {
                                Text("Data-base do extrato · " + date.formatted(date: .numeric, time: .omitted))
                                    .font(.caption2)
                            } else {
                                Text("Movimentações registradas. O saldo usa as posições e o caixa já avaliados.")
                                    .font(.caption2)
                            }
                        }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .padding(10)
                    .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityIdentifier("wealth-import-milestone")
                    .accessibilityAddTraits(selectedDate == item.snapshot.date ? .isSelected : [])
                }
                if visible.count > 3 {
                    Button(showAllImports ? "Mostrar menos importações" : "Mostrar todas as importações") {
                        showAllImports.toggle()
                    }.buttonStyle(.bordered)
                }
            }
        }
    }

    private var periodPicker: some View {
        HStack(spacing: 4) {
            ForEach(PortfolioPeriod.allCases) { option in
                Button { period = option } label: {
                    Text(option.rawValue).font(.caption.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(period == option ? Theme.midnight : .white)
                        .background(period == option ? Theme.cyan : .white.opacity(0.08), in: Capsule())
                }.buttonStyle(.plain).accessibilityIdentifier("portfolio-period-\(option.rawValue)")
                    .accessibilityAddTraits(period == option ? .isSelected : [])
                    .accessibilityValue(period == option ? "Selecionado" : "")
            }
        }
    }
}
