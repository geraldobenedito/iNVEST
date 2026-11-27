import SwiftUI
import Charts
import InvestCore

struct PortfolioCompass: View {
    var portfolio: Portfolio
    var hideValues: Bool
    @State private var angle: Double?
    @State private var selectedClass: AssetClass?
    private var rows: [AllocationRow] { RadarEngine.allocation(portfolio).filter { $0.value > 0 } }
    private var selected: AllocationRow? {
        if let selectedClass { return rows.first { $0.id == selectedClass } }
        guard let angle else { return nil }
        var accumulated = 0.0
        for row in rows { accumulated += FinancialFormat.double(row.value); if angle < accumulated { return row } }
        return nil
    }
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        Card {
            SectionHeading(title: "Como sua carteira se distribui", caption: "Toque em uma classe para explorar")
            if !rows.isEmpty {
                if typeSize.isAccessibilitySize {
                    VStack(spacing: 20) { chart.frame(height: 180); legend }
                } else {
                    HStack(spacing: 18) { chart.frame(width: 144, height: 160); legend }
                }
            } else {
                Text("As classes aparecerão quando houver posições avaliadas.").font(.subheadline).foregroundStyle(Theme.muted)
            }
        }
    }
    private var chart: some View {
        Chart(rows) { row in
            SectorMark(angle: .value("Valor", FinancialFormat.double(row.value)), innerRadius: .ratio(0.78),
                       outerRadius: .ratio(selected == nil || selected?.id == row.id ? 1 : 0.94), angularInset: 3)
                .cornerRadius(4).foregroundStyle(Theme.color(row.assetClass).opacity(selected == nil || selected?.id == row.id ? 1 : 0.22))
        }.chartAngleSelection(value: $angle)
            .chartBackground { _ in
                VStack(spacing: 5) {
                    Text(selected.map { FinancialFormat.number($0.currentPercent) + "%" } ?? "\(rows.count)")
                        .font(.system(.title2, design: .rounded).weight(.semibold)).contentTransition(.numericText())
                    Text(selected?.assetClass.title ?? "classes").font(.caption2).foregroundStyle(Theme.muted)
                        .accessibilityIdentifier("allocation-selected-name")
                }.frame(maxWidth: 110).multilineTextAlignment(.center).accessibilityElement(children: .combine)
            }.onChange(of: angle) { _, value in if value != nil { selectedClass = nil } }
    }
    private var legend: some View {
        VStack(spacing: 8) {
            ForEach(rows) { row in
                Button {
                    let old = selected?.id; angle = nil; selectedClass = old == row.id ? nil : row.id
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            Circle().fill(Theme.color(row.assetClass)).frame(width: 6, height: 6)
                            Text(row.assetClass.title).font(.caption.weight(.medium))
                            Spacer(minLength: 2)
                            Text("\(FinancialFormat.number(row.currentPercent, digits: 1))%").font(.caption2).monospacedDigit()
                        }
                        Text(FinancialFormat.money(row.value)).font(.caption2).foregroundStyle(Theme.muted).moneyPrivacy(hideValues)
                    }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.horizontal,10).padding(.vertical,6)
                        .background(selected?.id == row.id ? Theme.ice:Theme.background.opacity(0.55),in:RoundedRectangle(cornerRadius:10))
                        .overlay {RoundedRectangle(cornerRadius:10).strokeBorder(selected?.id == row.id ? Theme.blue:Theme.border)}
                        .contentShape(RoundedRectangle(cornerRadius:10))
                }.buttonStyle(.plain).accessibilityIdentifier("allocation-\(row.id.rawValue)")
                    .accessibilityValue(selected?.id == row.id ? "Selecionada" : "")
            }
        }
    }
}
