import SwiftUI
import Charts
import InvestCore

extension Theme {
    static let coral = Color(hex: 0xBC364B)
    static func indicatorColor(_ id: IndicatorID) -> Color {
        switch id {
        case .selic, .cdi: blue
        case .ipca12, .ipcaMonthly: Color(hex: 0x6654CF)
        case .usd, .eur: Color(hex: 0x007F99)
        case .bitcoin: Color(hex: 0x16336D)
        }
    }
}

struct OrbitArtwork: View {
    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width * 0.90, y: size.height * 0.15)
            for i in 0..<5 {
                let radius = CGFloat(64 + i * 42)
                context.stroke(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)), with: .color(Theme.cyan.opacity(0.10)), lineWidth: 1)
            }
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct IndicatorSparkline: View {
    var series: IndicatorSeries
    var color: Color = Theme.blue
    var body: some View {
        if series.points.count >= 2 {
            Chart(series.points) { point in
                LineMark(x: .value("Data", point.date), y: .value("Valor", FinancialFormat.double(point.value)))
                    .interpolationMethod(series.id == .selic ? .stepEnd : .linear)
                    .foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
            }.chartXAxis(.hidden).chartYAxis(.hidden).chartYScale(domain: .automatic(includesZero: false)).accessibilityHidden(true)
        }
    }
}

struct IndicatorTile: View {
    var id: IndicatorID
    var series: IndicatorSeries?
    var isLoading: Bool
    var failed: Bool = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: id.icon).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.indicatorColor(id))
                    .frame(width: 34, height: 34).background(Theme.indicatorColor(id).opacity(0.09), in: Circle())
                Spacer(); Image(systemName: "arrow.up.right").font(.caption2).foregroundStyle(Theme.muted)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(id.title).font(.subheadline.weight(.semibold))
                Text(series.flatMap { s in s.latest.map { s.formatted($0.value) } } ?? "—")
                    .font(.system(.title2, design: .rounded).weight(.semibold)).monospacedDigit()
                    .minimumScaleFactor(0.55).lineLimit(1).contentTransition(.numericText())
                Text(id.series != nil ? id.unit : id.symbol).font(.caption2).foregroundStyle(Theme.muted)
            }
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    if let series, let point = series.latest {
                        if let change = series.changePercent { MarketChange(value: change) }
                        Text(failed ? "Último dado salvo" : series.isStale() ? "Referência anterior" : reference(point.date))
                            .font(.caption2).foregroundStyle(failed || series.isStale() ? Theme.amber : Theme.muted)
                    } else { Text(isLoading ? "Consultando…" : "Indisponível").font(.caption2).foregroundStyle(Theme.muted) }
                }
                Spacer(minLength: 0)
                if let series { IndicatorSparkline(series: series, color: Theme.indicatorColor(id)).frame(width: 54, height: 24) }
            }
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 180)
            .background(.white, in: RoundedRectangle(cornerRadius: 24))
            .overlay(alignment: .bottomLeading) { Rectangle().fill(Theme.indicatorColor(id).opacity(0.28)).frame(width: 36, height: 3).padding(.leading, 18) }
            .contentShape(RoundedRectangle(cornerRadius: 24)).accessibilityElement(children: .combine)
    }
    private func reference(_ date: Date) -> String {
        id.isMonthly ? date.formatted(.dateTime.month(.abbreviated).year()) : date.formatted(date: .numeric, time: .omitted)
    }
}

struct MarketChange: View {
    var value: Decimal
    var body: some View {
        Label("\(value > 0 ? "+" : "")\(FinancialFormat.number(value))%", systemImage: value < 0 ? "arrow.down.right" : value > 0 ? "arrow.up.right" : "minus")
            .font(.caption.weight(.semibold)).foregroundStyle(value < 0 ? Theme.coral : Theme.blue)
    }
}

struct MarketPulseStrip: View {
    @Environment(InvestStore.self) private var store
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("O pulso do mercado").font(.headline); Spacer()
                NavigationLink { MarketView() } label: { Image(systemName: "arrow.up.right").font(.subheadline) }.accessibilityLabel("Ver indicadores do mercado")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach([IndicatorID.selic, .usd, .ipca12]) { id in
                        NavigationLink { IndicatorDetailView(id: id) } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 6) { Circle().fill(Theme.indicatorColor(id)).frame(width: 5, height: 5); Text(id.title).font(.caption) }
                                Text(store.indicator(id).flatMap { s in s.latest.map { s.formatted($0.value) } } ?? "—").font(.system(.headline, design: .rounded)).monospacedDigit()
                                Text(id.unit == "BRL" ? "cotação de compra" : id.unit).font(.caption2).foregroundStyle(Theme.muted)
                                if let series = store.indicator(id), let point = series.latest {
                                    Text(series.isStale() || store.indicatorFailures[id] != nil ? "Referência salva" : id.isMonthly ? point.date.formatted(.dateTime.month(.abbreviated).year()) : point.date.formatted(date: .numeric, time: .omitted))
                                        .font(.caption2).foregroundStyle(series.isStale() ? Theme.amber : Theme.muted)
                                }
                            }.frame(width: 132, alignment: .leading).padding(15).background(.white, in: RoundedRectangle(cornerRadius: 18))
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
