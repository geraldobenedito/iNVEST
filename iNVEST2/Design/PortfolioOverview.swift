import SwiftUI
import Charts
import InvestCore

struct PortfolioOverview: View {
    var portfolio: Portfolio
    var hideValues: Bool
    var onTogglePrivacy: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var period: PortfolioPeriod = .all
    @State private var selectedDate: Date?
    private var points: [ValuationSnapshot] { PortfolioTimeline.points(portfolio.history, period: period) }
    private var domain: ClosedRange<Double> {
        let values = points.map { FinancialFormat.double($0.total) }
        let low = values.min() ?? 0, high = values.max() ?? 1
        let margin = max((high - low) * 0.18, max(abs(high) * 0.005, 1))
        return (low - margin)...(high + margin)
    }
    private var selection: ValuationSnapshot? {
        guard let selectedDate else { return nil }
        return points.min { abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate)) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label(portfolio.unpricedCount > 0 ? "Patrimônio parcial" : "Meu patrimônio", systemImage: "circle.grid.cross")
                    .font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.88))
                Spacer()
                Button(action: onTogglePrivacy) {
                    Image(systemName: hideValues ? "eye.slash" : "eye").frame(width: 44, height: 44)
                        .background(.white.opacity(0.10), in: Circle())
                }.accessibilityLabel(hideValues ? "Mostrar valores" : "Ocultar valores")
            }
            Text(hideValues ? "••••••" : !portfolio.positions.isEmpty && portfolio.unpricedCount == portfolio.positions.count ? "Sem avaliação" : FinancialFormat.money(portfolio.total))
                .font(.system(.largeTitle, design: .rounded).weight(.semibold)).monospacedDigit()
                .minimumScaleFactor(0.55).lineLimit(1).privacySensitive().accessibilityIdentifier("portfolio-current-total")
            HStack(spacing: 6) {
                Image(systemName: "doc.text").foregroundStyle(Theme.cyan)
                Text(portfolio.lastPositionDate.map { "Base de \($0.formatted(date: .numeric, time: .omitted))" } ?? "Posições informadas")
                Text("· \(portfolio.positions.count) \(portfolio.positions.count == 1 ? "posição" : "posições")")
            }.font(.caption2).foregroundStyle(.white.opacity(0.82))
            if let date = portfolio.positions.compactMap({ $0.appliedQuote?.date }).max() {
                Text("Inclui cotações brapi · última referência: \(date.formatted(date: .numeric, time: .shortened))")
                    .font(.caption2).foregroundStyle(.white.opacity(0.82))
            }
            if !hideValues { timeline }
            else {
                Label("Histórico oculto", systemImage: "lock").font(.caption).foregroundStyle(.white.opacity(0.8))
                    .frame(maxWidth: .infinity, minHeight: 90)
            }
        }.padding(22).foregroundStyle(.white)
            .background(Theme.hero, in: RoundedRectangle(cornerRadius: 28))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: period)
            .onChange(of: period) { _, _ in selectedDate = nil }
    }
    @ViewBuilder private var timeline: some View {
        if !points.isEmpty {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(selection.map { $0.date.formatted(date: .numeric, time: .omitted) } ?? "Evolução do patrimônio")
                        .font(.caption2).foregroundStyle(.white.opacity(0.82))
                    if let selection { Text(FinancialFormat.money(selection.total)).font(.subheadline.weight(.semibold)) }
                    else if let change = PortfolioTimeline.balanceChange(points) {
                        Text("\(change > 0 ? "+" : "")\(FinancialFormat.money(change)) no período").font(.caption.weight(.medium))
                    }
                }
                Spacer(minLength: 8)
                Text("\(points.count) \(points.count == 1 ? "registro" : "registros")").font(.caption2).foregroundStyle(.white.opacity(0.75))
            }
            Chart {
                ForEach(points) { point in
                    AreaMark(x: .value("Data", point.date), yStart: .value("Base", domain.lowerBound), yEnd: .value("Patrimônio", FinancialFormat.double(point.total)))
                        .foregroundStyle(LinearGradient(colors: [Theme.cyan.opacity(0.28), .clear], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Data", point.date), y: .value("Patrimônio", FinancialFormat.double(point.total)))
                        .foregroundStyle(Theme.cyan).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    if points.count == 1 {
                        PointMark(x: .value("Data", point.date), y: .value("Patrimônio", FinancialFormat.double(point.total)))
                            .foregroundStyle(Theme.cyan)
                    }
                }
                if let selection {
                    RuleMark(x: .value("Data", selection.date)).foregroundStyle(.white.opacity(0.35))
                    PointMark(x: .value("Data", selection.date), y: .value("Patrimônio", FinancialFormat.double(selection.total)))
                        .foregroundStyle(.white).symbolSize(40)
                }
            }.frame(height: 110).chartYAxis(.hidden)
                .chartYScale(domain: domain)
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                        AxisValueLabel(format: .dateTime.day().month(.abbreviated)).foregroundStyle(.white.opacity(0.8))
                    }
                }.chartXSelection(value: $selectedDate).accessibilityIdentifier("portfolio-timeline")
            if let first = points.first, let last = points.last {
                Text(points.count == 1 ? "Registro em \(last.date.formatted(date: .numeric, time: .omitted))" : "\(first.date.formatted(date: .numeric, time: .omitted)) a \(last.date.formatted(date: .numeric, time: .omitted))")
                    .font(.caption2).foregroundStyle(.white.opacity(0.8))
            }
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
            Text("Inclui aportes e retiradas. Não representa rentabilidade.")
                .font(.caption2).foregroundStyle(.white.opacity(0.82))
        } else {
            HStack(spacing: 12) {
                Image(systemName: "chart.xyaxis.line").font(.title2).foregroundStyle(Theme.cyan)
                Text("Importe sua posição para começar o histórico.").font(.caption).foregroundStyle(.white.opacity(0.85))
            }.padding(.vertical, 12)
        }
    }
}
