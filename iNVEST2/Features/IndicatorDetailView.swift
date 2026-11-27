import SwiftUI
import Charts
import InvestCore

private enum HistoryWindow: String, CaseIterable { case month = "1M", quarter = "3M", all = "Tudo" }

struct IndicatorDetailView: View {
    @Environment(InvestStore.self) private var store
    let id: IndicatorID
    @State private var window: HistoryWindow = .all
    @State private var selectedDate: Date?
    @State private var historyError: String?
    @State private var loadingHistory = false
    private var series: IndicatorSeries? { store.indicator(id) }
    private var visiblePoints: [IndicatorPoint] {
        guard let series else { return [] }
        let months = window == .month ? 1 : window == .quarter ? 3 : nil
        guard let months, let last = series.latest?.date,
              let cutoff = MarketClient.brazilCalendar.date(byAdding: .month, value: -months, to: last) else { return series.points }
        return series.points.filter { $0.date >= cutoff }
    }
    private var selected: IndicatorPoint? {
        guard let selectedDate else { return series?.latest }
        return visiblePoints.min { abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate)) }
    }
    private var domain: ClosedRange<Double> {
        let values = visiblePoints.map { FinancialFormat.double($0.value) }
        let low = values.min() ?? 0, high = values.max() ?? 1
        let margin = max((high - low) * 0.15, max(abs(high) * 0.015, 0.01))
        return (low - margin)...(high + margin)
    }
    var body: some View {
        Screen {
            VStack(alignment: .leading, spacing: 12) {
                HStack { Tag(text: id.source); Spacer(); Image(systemName: id.icon).font(.title).foregroundStyle(Theme.indicatorColor(id)) }
                Text(id.title).font(.system(.largeTitle, design: .default))
                if let series, let point = selected {
                    Text(series.formatted(point.value)).font(.system(size: 48, weight: .medium, design: .rounded)).monospacedDigit().minimumScaleFactor(0.55).lineLimit(1).contentTransition(.numericText())
                    Text(id.unit == "BRL" ? "Cotação de compra em reais" : id.unit).font(.subheadline).foregroundStyle(Theme.muted)
                    Text(reference(point.date)).font(.caption).foregroundStyle(Theme.muted)
                    if selectedDate == nil, let change = series.changePercent { MarketChange(value: change) }
                } else {
                    Text("Aguardando publicação").font(.title2)
                    Text(store.indicatorFailures[id] ?? "Consulte a fonte para carregar o indicador.").font(.subheadline).foregroundStyle(Theme.muted)
                }
            }
            Card {
                HStack { Text("Evolução histórica").font(.headline); Spacer(); if loadingHistory { ProgressView().controlSize(.small) } }
                if visiblePoints.count >= 2 {
                    Picker("Período do gráfico", selection: $window) { ForEach(HistoryWindow.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                    historyChart
                    Label("Toque ou deslize no gráfico para explorar", systemImage: "hand.draw").font(.caption2).foregroundStyle(Theme.muted)
                    Text("\(visiblePoints.count) observações no período disponível.").font(.caption2).foregroundStyle(Theme.muted)
                } else {
                    ContentUnavailableView("Histórico ainda indisponível", systemImage: "chart.xyaxis.line", description: Text("O valor mais recente continua separado da disponibilidade da série histórica."))
                }
                if let historyError { Text(historyError).font(.caption).foregroundStyle(Theme.amber) }
            }
            Card {
                SectionHeading(title: "Entenda o indicador")
                Text(id.explanation).font(.subheadline).foregroundStyle(Theme.muted)
                Divider()
                sourceRow("Fonte", id.source)
                if let series {
                    sourceRow("Consulta realizada", series.fetchedAt.formatted(date: .numeric, time: .shortened))
                    if series.isStale() || store.indicatorFailures[id] != nil { Tag(text: "Última referência disponível", color: Theme.amber) }
                    Link(destination: series.sourceURL) { Label("Consultar dados na fonte", systemImage: "arrow.up.right.square").font(.subheadline.bold()) }
                }
                Text(id.isMonthly ? "A referência é o mês da inflação, não o dia em que ela foi consultada." : "Última observação publicada pelo provedor. A consulta não garante tempo real.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
        }.navigationTitle(id.title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await store.refreshIndicators(force: true); await loadHistory() } } label: { Image(systemName: "arrow.clockwise") }.accessibilityLabel("Atualizar \(id.title)").disabled(store.isRefreshingIndicators)
            } }
            .task { await store.refreshIndicators(); await loadHistory() }
            .onChange(of: window) { _, _ in selectedDate = nil }
    }
    private var historyChart: some View {
        Chart {
            ForEach(visiblePoints) { point in
                AreaMark(x: .value("Data", point.date), yStart: .value("Base", domain.lowerBound), yEnd: .value("Valor", FinancialFormat.double(point.value)))
                    .interpolationMethod(id == .selic ? .stepEnd : .linear)
                    .foregroundStyle(LinearGradient(colors: [Theme.indicatorColor(id).opacity(0.20), Theme.indicatorColor(id).opacity(0.01)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Data", point.date), y: .value("Valor", FinancialFormat.double(point.value)))
                    .interpolationMethod(id == .selic ? .stepEnd : .linear).foregroundStyle(Theme.indicatorColor(id)).lineStyle(.init(lineWidth: 2.5))
            }
            if selectedDate != nil, let point = selected {
                RuleMark(x: .value("Referência", point.date)).foregroundStyle(Theme.muted.opacity(0.4)).lineStyle(.init(lineWidth: 1, dash: [4]))
                PointMark(x: .value("Data", point.date), y: .value("Valor", FinancialFormat.double(point.value))).foregroundStyle(Theme.indicatorColor(id)).symbolSize(65)
            }
        }.chartYScale(domain: domain).chartXSelection(value: $selectedDate)
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated).day()) } }
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) }
            .frame(height: 230).padding(.top, 12)
    }
    private func sourceRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) { Text(title).foregroundStyle(Theme.muted); Spacer(); Text(value).multilineTextAlignment(.trailing) }.font(.caption)
    }
    private func reference(_ date: Date) -> String {
        if id.isMonthly { return "Referência: " + date.formatted(.dateTime.month(.wide).year()) }
        return "Observação: " + date.formatted(date: .numeric, time: id.series == nil ? .shortened : .omitted)
    }
    private func loadHistory() async {
        guard id.series == nil, !loadingHistory else { return }
        loadingHistory = true; historyError = nil; defer { loadingHistory = false }
        do { try await store.loadIndicatorHistory(id) }
        catch is CancellationError { return }
        catch { historyError = "Não foi possível atualizar o histórico. O último valor foi preservado." }
    }
}
