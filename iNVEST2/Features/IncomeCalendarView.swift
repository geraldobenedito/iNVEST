import Charts
import InvestCore
import SwiftUI

struct IncomeCalendarView: View {
    @Environment(InvestStore.self) private var store
    @State private var selected: Date?

    var body: some View {
        Screen {
            if let calendar = store.financialCalendar {
                CalendarSummary(calendar: calendar)
                if !store.hideValues {
                    Card {
                        SectionHeading(title: "Próximos 12 meses", caption: "Valor líquido informado por tipo de pagamento")
                        CalendarChart(months: calendar.months)
                    }
                }
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(calendar.months) { month in
                        Card {
                            Button {
                                selected = selected == month.date ? nil : month.date
                            } label: {
                                Label(planMonthTitle(month.date) + " · \(month.entries.count) eventos",
                                      systemImage: selected == month.date ? "chevron.down" : "chevron.right")
                            }.buttonStyle(ActionSurfaceStyle())
                            if selected == month.date {
                                if month.entries.isEmpty { Text("Sem eventos conhecidos neste mês.").font(.subheadline) }
                                ForEach(month.entries) { entry in CalendarPaymentRow(entry: entry) }
                            }
                        }
                    }
                }
            } else {
                ProgressView("Preparando calendário…")
            }
            NavigationLink(value: JourneyRoute.retirementPayments) {
                Label("Conferir parcelas e cupons", systemImage: "calendar.badge.plus")
            }.buttonStyle(ActionSurfaceStyle())
        }
        .navigationTitle("Calendário de renda").navigationBarTitleDisplayMode(.inline)
    }
}

struct CalendarSummary: View {
    @Environment(InvestStore.self) private var store
    let calendar: FinancialCalendar

    var body: some View {
        Card {
            SectionHeading(title: "Próximos 90 dias", caption: "Inclui apenas eventos futuros conhecidos")
            if let value = calendar.next90Days {
                PlanAmountRow(title: "Líquido previsto", value: value, hidden: store.hideValues)
            } else {
                Text("Valor líquido a conferir").font(.subheadline)
            }
            if let gross = calendar.next90DaysGrossOnly {
                PlanAmountRow(title: "Mais pagamentos só com valor bruto", value: gross, hidden: store.hideValues)
            }
            if calendar.hasGrossOrUnknown {
                Label("Previsão parcial", systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(Theme.amber)
            }
        }
    }
}

private struct CalendarChart: View {
    let months: [FinancialCalendar.Month]

    private struct Bar: Identifiable {
        let month: Date
        let kind: FinancialPaymentKind
        let amount: Decimal
        var id: String { String(month.timeIntervalSince1970) + kind.rawValue }
    }

    private var bars: [Bar] {
        months.flatMap { month in
            let amounts = Dictionary(grouping: month.entries.filter { $0.status != .received }, by: \.kind)
            return FinancialPaymentKind.allCases.compactMap { kind in
                let sum = amounts[kind, default: []].compactMap(\.net).reduce(0, +)
                return sum > 0 ? Bar(month: month.date, kind: kind, amount: sum) : nil
            }
        }
    }

    var body: some View {
        let data = bars
        if data.isEmpty {
            Text("O gráfico aparece quando há pagamentos com valor líquido previsto.").font(.caption)
        } else {
            Chart(data) { row in
                BarMark(x: .value("Mês", row.month, unit: .month),
                        y: .value("Valor líquido", FinancialFormat.double(row.amount)))
                    .foregroundStyle(by: .value("Tipo", row.kind.title))
            }
            .chartForegroundStyleScale([
                FinancialPaymentKind.distribution.title: Theme.blue,
                FinancialPaymentKind.coupon.title: Color(hex: 0x6849BA),
                FinancialPaymentKind.rental.title: Color(hex: 0x08766D),
                FinancialPaymentKind.amortization.title: Theme.midnight,
                FinancialPaymentKind.redemption.title: Theme.amber
            ])
            .chartXScale(domain: (months.first?.date ?? Date())...(months.last.flatMap {
                JourneyEngine.calendar.date(byAdding: .month, value: 1, to: $0.date)
            } ?? Date()))
            .chartXAxis {
                AxisMarks(values: .stride(by: .month, count: 2)) { _ in
                    AxisTick()
                    AxisValueLabel(format: .dateTime.month(.abbreviated))
                }
            }
            .frame(height: 174)
        }
    }
}

private struct CalendarPaymentRow: View {
    @Environment(InvestStore.self) private var store
    let entry: FinancialPayment

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(entry.name).font(.subheadline.bold())
            Text((entry.source.contains("competência mensal") ? "Estimativa mensal" : entry.date.formatted(.dateTime.day().month())) + " · " + entry.kind.title + " · " + entry.status.title)
                .font(.caption).foregroundStyle(Theme.muted)
            if let value = entry.net {
                PlanAmountRow(title: "Valor líquido", value: value, hidden: store.hideValues)
            } else if let value = entry.gross {
                PlanAmountRow(title: "Valor bruto", value: value, hidden: store.hideValues)
            } else {
                Text("Valor a conferir").font(.subheadline)
            }
            Text(entry.source + (entry.reference.map { " · " + $0.formatted(date: .numeric, time: .omitted) } ?? ""))
                .font(.caption).foregroundStyle(Theme.muted)
            if !entry.owners.isEmpty {
                Text(entry.owners.joined(separator: " · ")).font(.caption).foregroundStyle(Theme.muted)
            }
            if !entry.participatesInPlan {
                Label("Destinado a outro objetivo", systemImage: "flag").font(.caption)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
