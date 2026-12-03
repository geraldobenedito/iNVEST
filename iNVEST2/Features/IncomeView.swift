import SwiftUI
import Charts
import InvestCore

struct IncomeView:View {
    @Environment(InvestStore.self) private var store
    @Environment(AppRouter.self) private var router
    @State private var showEntry=false
    @AppStorage("income.showRentals") private var showRentals = true
    @State private var expanded:Set<Int>=[JourneyEngine.calendar.component(.year,from:Date())]
    @State private var prepared: IncomeScreenData?
    private var ready: IncomeScreenData? {
        guard let dashboard = store.journey, prepared?.now == dashboard.now else { return nil }
        return prepared
    }

    private func prepare() async {
        guard let dashboard = store.journey, prepared?.now != dashboard.now else { return }
        let portfolio = store.canonicalPortfolio
        let scope = store.familyScope
        let result = await Task.detached(priority: .userInitiated) {
            let properties = JourneyEngine.scoped(portfolio, scope).wealthState.properties
            return IncomeScreenData(dashboard: dashboard, properties: properties)
        }.value
        guard !Task.isCancelled, store.journey?.now == result.now else { return }
        prepared = result
    }

    var body:some View {
        Screen {
            PageHeading(eyebrow:"Recebimentos",title:"Sua renda, no tempo.",subtitle:"Ano, mês e cada item do seu extrato.")
            NavigationLink(value: JourneyRoute.incomeCalendar) {
                Label("Calendário de pagamentos", systemImage: "calendar")
            }.buttonStyle(ActionSurfaceStyle())
            Card {
                Text(store.incomeTitle).font(.headline)
                if let d=store.journey {
                    Text("Mês corrente · " + IncomeChartPeriod.monthLabel(d.now, wide: true))
                        .font(.subheadline).foregroundStyle(Theme.muted)
                        .accessibilityIdentifier("income-current-month")
                    Text(d.income.month==0 && d.income.costs==0 && !d.income.monthComplete ? "A conferir":FinancialFormat.money(d.income.month-d.income.costs)).font(.title.bold()).moneyPrivacy(store.hideValues)
                    Text("Recebimentos passivos menos custos pagos no mês. \(d.income.monthComplete ? "Cobertura confirmada.":"Total parcial · cobertura pendente.") IR não é apurado.").font(.caption)
                }
                PrimaryButton(title:"Registrar renda ou custo",icon:"plus.circle") {showEntry=true}
                Button {router.open(.coverage)} label:{Label("Conferir classificação e cobertura",systemImage:"checkmark.shield")}.buttonStyle(ActionSurfaceStyle())
            }
            if let data = ready, let dashboard = store.journey {
                IncomeHistoryChart(data: data, hideValues: store.hideValues, showRentals: $showRentals)
                if showRentals {
                    Card {
                        SectionHeading(title: "Aluguéis por imóvel", caption: nil)
                        rentalSummary(dashboard, properties: data.properties)
                    }
                }
                LazyVStack(alignment: .leading, spacing: 24) {
                    ForEach(showRentals ? data.yearsWithRent : data.years, id: \.self) { year in
                        Card {
                            let annual = data.receivedByYear[year] ?? []
                            let annualEstimate = data.rentByYear[year]
                            Button {
                                if expanded.contains(year) {expanded.remove(year)}else{expanded.insert(year)}
                            } label: {
                                HStack(alignment:.center,spacing:12) {
                                    VStack(alignment:.leading,spacing:6) {
                                        Text(String(year)).font(.title3.bold())
                                        Text("Renda passiva conhecida: "+total(annual)).font(.subheadline).moneyPrivacy(store.hideValues)
                                        if showRentals { RentalHistoryCaption(receipts: annual, estimate: annualEstimate, hidden: store.hideValues) }
                                        Text("Valores registrados · confira a cobertura dos meses").font(.caption).foregroundStyle(Theme.muted)
                                    }
                                    Spacer(minLength:8)
                                    Image(systemName:expanded.contains(year) ? "chevron.up":"chevron.down").font(.subheadline.bold())
                                }
                            }.buttonStyle(ActionSurfaceStyle()).accessibilityIdentifier("income-year-"+String(year)).accessibilityValue(expanded.contains(year) ? "Expandido":"Recolhido")
                            if expanded.contains(year) {
                                VStack(alignment:.leading,spacing:10) {
                                    ForEach((1...12).reversed(),id:\.self) {month in
                                        let date=JourneyEngine.calendar.date(from:DateComponents(year:year,month:month,day:1))!
                                        if date<=Date() {
                                            let entries = data.receivedByMonth[date] ?? []
                                            NavigationLink(value:JourneyRoute.month(date)) {
                                                HStack(spacing:12) {
                                                    Image(systemName:"calendar").frame(width:24)
                                                    VStack(alignment:.leading,spacing:5) {
                                                        Text(date.formatted(.dateTime.month(.wide)).capitalized).font(.subheadline.bold())
                                                        Text(total(entries)+" · \(entries.count) registros").font(.caption).foregroundStyle(Theme.muted).moneyPrivacy(store.hideValues)
                                                        if showRentals { RentalHistoryCaption(receipts: entries, estimate: data.rentByMonth[date], hidden: store.hideValues) }
                                                    }.frame(maxWidth:.infinity,alignment:.leading)
                                                    Image(systemName:"chevron.right").font(.caption.bold())
                                                }
                                            }.buttonStyle(ActionSurfaceStyle()).accessibilityIdentifier("income-month-\(year)-\(month)")
                                        }
                                    }
                                }.frame(maxWidth:.infinity,alignment:.leading)
                            }
                        }
                    }
                }
                Card {
                    SectionHeading(title:"Previsto",caption:"Separado do recebido · projeção cadastrada por você")
                    let forecast = data.forecast
                    if forecast.isEmpty {Text("Nenhuma previsão cadastrada.").font(.subheadline)}
                    ForEach(forecast) {receipt in NavigationLink(value:JourneyRoute.receipt(receipt.id)) {ReceiptRow(receipt:receipt)}.buttonStyle(ActionSurfaceStyle())}
                }
            } else {
                ProgressView("Carregando o histórico de renda…")
                    .frame(maxWidth: .infinity, minHeight: 100)
            }
        }.navigationTitle("Renda").navigationBarTitleDisplayMode(.inline)
        .task(id: store.journey?.now) { await prepare() }
        .sheet(isPresented:$showEntry) {NavigationStack {WealthEntryEditor(kind:"Renda ou custo")}}
    }
    @ViewBuilder private func rentalSummary(_ dashboard: JourneyDashboard, properties: [PropertyAsset]) -> some View {
        let assets = Dictionary(uniqueKeysWithValues: dashboard.passive.assets.map { ($0.id, $0) })
        let day = JourneyEngine.calendar.startOfDay(for: dashboard.now)
        let month = JourneyEngine.monthStart(dashboard.now)
        let receipts = dashboard.receipts.filter {
            $0.received && !$0.isExpense && $0.nature == .passive && $0.date >= month && $0.date <= dashboard.now
        }
        let receiptsByAsset = Dictionary(grouping: receipts, by: \.assetID)
        if properties.isEmpty {
            Text("Cadastre um imóvel com a finalidade Aluguel para acompanhar sua locação aqui.")
                .font(.subheadline).foregroundStyle(Theme.muted)
        } else {
            Text("Valores da visão selecionada. A estimativa do contrato e o recebido no mês são apresentados separadamente.")
                .font(.caption).foregroundStyle(Theme.muted)
            ForEach(properties) { property in
                Divider()
                let key = "property:" + property.id.uuidString
                let received = (receiptsByAsset[key] ?? []).compactMap(\.amount)
                VStack(alignment: .leading, spacing: 8) {
                    Text(property.name).font(.subheadline.bold())
                    Text(leaseStatus(property, on: day)).font(.caption).foregroundStyle(Theme.muted)
                    if let start = property.leaseStart {
                        Text("Início: " + start.formatted(date: .numeric, time: .omitted)
                             + " · " + (property.leaseEnd.map { "Até " + $0.formatted(date: .numeric, time: .omitted) } ?? "Prazo indeterminado"))
                            .font(.caption).foregroundStyle(Theme.muted)
                    }
                    if let estimate = assets[key]?.monthlyIncome, property.isRented(on: day) {
                        Text("Estimativa mensal: " + FinancialFormat.money(estimate)).moneyPrivacy(store.hideValues)
                    } else if property.isRented(on: day) {
                        Text("Estimativa mensal a conferir").foregroundStyle(Theme.muted)
                    }
                    if received.isEmpty {
                        Text("Sem recebimento com valor registrado neste mês").foregroundStyle(Theme.muted)
                    } else {
                        Text("Registrado no mês: " + FinancialFormat.money(received.reduce(0, +))).moneyPrivacy(store.hideValues)
                    }
                    NavigationLink {
                        WealthEntryEditor(kind: "Imóvel", property: property)
                    } label: {
                        Label("Ver cadastro do imóvel", systemImage: "house")
                    }.buttonStyle(ActionSurfaceStyle())
                }.font(.subheadline)
            }
        }
    }

    private func leaseStatus(_ property: PropertyAsset, on date: Date) -> String {
        let calendar = JourneyEngine.calendar
        if let end = property.leaseEnd, date > calendar.startOfDay(for: end) { return "Locação encerrada" }
        if let start = property.leaseStart, date < calendar.startOfDay(for: start) { return "Locação futura" }
        if !property.occupied { return "Imóvel desocupado" }
        return property.leaseStart == nil ? "Data de início a conferir" : "Locação vigente"
    }

    private func total(_ rows:[IncomeReceipt])->String {
        let amounts = rows.filter { $0.nature == .passive && !$0.isExpense }.compactMap(\.amount)
        return amounts.isEmpty ? "A conferir" : FinancialFormat.money(amounts.reduce(0, +))
    }
}
private struct IncomeScreenData: Sendable {
    let now: Date
    let properties: [PropertyAsset]
    let receivedByYear: [Int: [IncomeReceipt]]
    let receivedByMonth: [Date: [IncomeReceipt]]
    let forecast: [IncomeReceipt]
    let rentByMonth: [Date: Decimal]
    let rentByYear: [Int: Decimal]
    let years: [Int]
    let yearsWithRent: [Int]
    let monthly: [RealizedIncomePeriod]
    let yearly: [RealizedIncomePeriod]
    let monthlyWithoutRent: [RealizedIncomePeriod]
    let yearlyWithoutRent: [RealizedIncomePeriod]

    init(dashboard: JourneyDashboard, properties: [PropertyAsset]) {
        let calendar = JourneyEngine.calendar
        let now = dashboard.now
        self.now = now
        self.properties = properties.filter { $0.purpose == "Aluguel" }
        let received = dashboard.receipts.filter { $0.received && $0.date <= now }
        let withoutRent = received.filter { !$0.isRentalReceipt }
        receivedByYear = Dictionary(grouping: received) { calendar.component(.year, from: $0.date) }
        receivedByMonth = Dictionary(grouping: received) { JourneyEngine.monthStart($0.date) }
        forecast = dashboard.receipts.filter { !$0.received }
        rentByMonth = JourneyEngine.contractRentByMonth(properties, now: now)
        var annualRent: [Int: Decimal] = [:]
        for (date, amount) in rentByMonth { annualRent[calendar.component(.year, from: date), default: 0] += amount }
        rentByYear = annualRent
        let years = Set(receivedByYear.keys).union([calendar.component(.year, from: now)])
        self.years = years.sorted(by: >)
        yearsWithRent = years.union(annualRent.keys).sorted(by: >)
        let pending = JourneyEngine.contractRentByMonth(properties, now: now, replacingWith: received)
        monthly = JourneyEngine.realizedIncomeHistory(received, yearly: false, now: now, contractRent: pending)
        yearly = JourneyEngine.realizedIncomeHistory(received, yearly: true, now: now, contractRent: pending)
        monthlyWithoutRent = JourneyEngine.realizedIncomeHistory(withoutRent, yearly: false, now: now)
        yearlyWithoutRent = JourneyEngine.realizedIncomeHistory(withoutRent, yearly: true, now: now)
    }
}

private enum IncomeChartPeriod: String, CaseIterable {
    case monthly = "Últimos 12 meses"
    case yearly = "Ano a ano"

    static func monthLabel(_ date: Date, wide: Bool) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "pt_BR")
        formatter.calendar = JourneyEngine.calendar
        formatter.timeZone = JourneyEngine.calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate(wide ? "MMMM yyyy" : "MMM")
        return formatter.string(from: date).replacingOccurrences(of: ".", with: "")
    }

    func label(_ date: Date, forAxis: Bool = false) -> String {
        if self == .yearly { return String(JourneyEngine.calendar.component(.year, from: date)) }
        return Self.monthLabel(date, wide: !forAxis)
    }
}

private struct RentalHistoryCaption: View {
    let receipts: [IncomeReceipt]
    let estimate: Decimal?
    let hidden: Bool

    var body: some View {
        let rents = receipts.filter(\.isRentalReceipt).compactMap(\.amount)
        if !rents.isEmpty {
            Label("Aluguel recebido: " + FinancialFormat.money(rents.reduce(0, +)), systemImage: "house.fill")
                .font(.caption).foregroundStyle(IncomeHistorySeries.rent.color).moneyPrivacy(hidden)
        }
        if let estimate {
            Label("Aluguel estimado: " + FinancialFormat.money(estimate), systemImage: "calendar")
                .font(.caption).foregroundStyle(IncomeHistorySeries.rent.color).moneyPrivacy(hidden)
        }
    }
}

private enum IncomeHistorySeries: String {
    case other = "Demais rendas líquidas"
    case rent = "Aluguel recebido"
    case estimate = "Aluguel estimado"

    var color: Color {
        switch self {
        case .other: Theme.blue
        case .rent: Color(hex: 0x00645F)
        case .estimate: Color(hex: 0x388E83)
        }
    }
}

private struct IncomeHistoryChart: View {
    let data: IncomeScreenData
    let hideValues: Bool
    @Binding var showRentals: Bool
    @State private var period = IncomeChartPeriod.monthly
    @State private var selectedLabel: String?

    var body: some View {
        Card {
            SectionHeading(title: "Evolução da renda líquida",
                           caption: showRentals ? "Renda realizada e aluguéis ainda estimados." : "Renda líquida sem aluguéis.")
            Picker("Período do gráfico", selection: $period) {
                ForEach(IncomeChartPeriod.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("income-history-period")
            .onChange(of: period) { _, _ in selectedLabel = nil }

            Toggle("Mostrar aluguéis de imóveis", isOn: $showRentals)
                .font(.subheadline.weight(.semibold)).tint(Theme.blue)
                .accessibilityIdentifier("income-show-rentals")
                .onChange(of: showRentals) { _, _ in selectedLabel = nil }

            if hideValues {
                Label("Gráfico oculto", systemImage: "eye.slash").foregroundStyle(Theme.muted)
            } else {
                let history = period == .monthly
                    ? (showRentals ? data.monthly : data.monthlyWithoutRent)
                    : (showRentals ? data.yearly : data.yearlyWithoutRent)
                if history.contains(where: { $0.net != nil || (showRentals && $0.rentEstimate != nil) }) {
                    chart(history)
                    if showRentals {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach([IncomeHistorySeries.other, .rent, .estimate], id: \.self) { series in
                                HStack(spacing: 6) {
                                    Image(systemName: "square.fill")
                                        .foregroundStyle(series.color).accessibilityHidden(true)
                                    Text(series.rawValue).foregroundStyle(Theme.ink)
                                }.font(.caption)
                            }
                        }
                        Text("A barra soma a renda realizada e os aluguéis ainda estimados. Para cada imóvel e mês, o recebimento substitui a estimativa.")
                            .font(.caption).foregroundStyle(Theme.muted)
                    }
                    if let item = history.first(where: { period.label($0.start) == selectedLabel }) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(period.label(item.start).capitalized).font(.subheadline.bold())
                            ForEach(series(for: item), id: \.0) { series, amount in
                                Text(series.rawValue + ": " + FinancialFormat.money(amount)).font(.caption)
                            }
                        }.accessibilityIdentifier("income-history-selection")
                    }
                    Text(period == .monthly ? "Inclui o mês em andamento." : "O ano corrente está em andamento.")
                        .font(.caption).foregroundStyle(Theme.muted)
                } else {
                    Text("Ainda não há valores para este período.")
                        .font(.subheadline).foregroundStyle(Theme.muted)
                }
                Text("A cobertura dos recebimentos pode ser parcial.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
        }
    }

    private func series(for item: RealizedIncomePeriod) -> [(IncomeHistorySeries, Decimal)] {
        let values: [(IncomeHistorySeries, Decimal?)] = showRentals
            ? [(.other, item.otherNet), (.rent, item.rentReceived), (.estimate, item.rentEstimate)]
            : [(.other, item.otherNet)]
        return values.compactMap { series, value in value.map { (series, $0) } }
    }

    private func chart(_ history: [RealizedIncomePeriod]) -> some View {
        let labels = history.map { period.label($0.start) }
        let axisLabels = Dictionary(uniqueKeysWithValues: zip(labels, history.map { period.label($0.start, forAxis: true) }))
        let stride = period == .monthly ? 2 : max(1, (labels.count + 5) / 6)
        let ticks = labels.enumerated().compactMap { index, label in
            index.isMultiple(of: stride) || index == labels.count - 1 ? label : nil
        }
        return Chart {
            ForEach(Array(zip(history, labels)), id: \.0.id) { item, label in
                ForEach(series(for: item), id: \.0) { series, amount in
                    if amount == 0 {
                        PointMark(x: .value("Período", label), y: .value("Renda líquida", 0.0))
                            .foregroundStyle(series.color)
                            .accessibilityLabel(label + " · " + series.rawValue).accessibilityValue(FinancialFormat.money(amount))
                    } else {
                        BarMark(x: .value("Período", label), y: .value("Renda líquida", FinancialFormat.double(amount)), stacking: .standard)
                            .foregroundStyle(by: .value("Série", series.rawValue))
                            .opacity(selectedLabel == nil || selectedLabel == label ? 1 : 0.45)
                            .accessibilityLabel(label + " · " + series.rawValue).accessibilityValue(FinancialFormat.money(amount))
                    }
                }
            }
            RuleMark(y: .value("Zero", 0.0)).foregroundStyle(Theme.muted.opacity(0.3)).accessibilityHidden(true)
        }
        .chartForegroundStyleScale([
            IncomeHistorySeries.other.rawValue: IncomeHistorySeries.other.color,
            IncomeHistorySeries.rent.rawValue: IncomeHistorySeries.rent.color,
            IncomeHistorySeries.estimate.rawValue: IncomeHistorySeries.estimate.color
        ])
        .chartLegend(.hidden)
        .chartXScale(domain: labels)
        .chartXAxis {
            AxisMarks(values: ticks) { axis in
                AxisValueLabel {
                    if let label = axis.as(String.self), let shortLabel = axisLabels[label] {
                        Text(shortLabel).font(.caption2)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks { axis in
                AxisGridLine()
                AxisValueLabel {
                    if let amount = axis.as(Double.self) {
                        Text(amount, format: .number.notation(.compactName)).font(.caption2)
                    }
                }
            }
        }
        .chartXSelection(value: $selectedLabel)
        .frame(height: 185)
        .accessibilityIdentifier("income-history-chart")
    }
}

struct ReceiptRow:View {
    @Environment(InvestStore.self) private var store
    let receipt:IncomeReceipt
    var body:some View {VStack(alignment:.leading,spacing:5) {HStack {Text(receipt.name).font(.subheadline.bold());Spacer();Text(receipt.amount.map(FinancialFormat.money) ?? "Sem valor").font(.subheadline.bold()).moneyPrivacy(store.hideValues)};Text("\(receipt.date.formatted(date:.numeric,time:.omitted)) · \(receipt.isExpense ? "Custo · ":"")\(receipt.nature.title)").font(.caption).foregroundStyle(Theme.muted);FamilyOwnerCaption(key:receipt.id)}.padding(.vertical,8)}
}
struct IncomeMonthView:View {
    @Environment(InvestStore.self) private var store
    @AppStorage("income.showRentals") private var showRentals = true
    let month:Date
    @State private var prepared: MonthData?

    private struct MonthInput: Equatable, Sendable {
        let month: Date
        let revision: Int
        let scope: FamilyScope
        let dashboardTime: Date
    }

    private struct MonthData: Sendable {
        let input: MonthInput
        let rows: [IncomeReceipt]
        let summary: IncomeSummary
        let rentEstimate: Decimal?
    }

    var body:some View {
        let input = store.journey.map {
            MonthInput(month: JourneyEngine.monthStart(month), revision: store.portfolioRevision,
                       scope: store.familyScope, dashboardTime: $0.now)
        }
        List {
            if let prepared, prepared.input == input {
                let summary = prepared.summary
                Section {
                    Text("Renda passiva conhecida: \(summary.month == 0 && !summary.monthComplete ? "A conferir" : FinancialFormat.money(summary.month))").moneyPrivacy(store.hideValues)
                    Text("Custos pagos: \(summary.costs == 0 && !summary.monthComplete ? "A conferir" : FinancialFormat.money(summary.costs))").moneyPrivacy(store.hideValues)
                    Text("Totais dos registros disponíveis. Meses sem cobertura confirmada não equivalem a renda zero.").font(.caption)
                }
                if showRentals && (prepared.rentEstimate != nil || prepared.rows.contains { $0.isRentalReceipt && $0.amount != nil && $0.date <= prepared.input.dashboardTime }) {
                    Section("Aluguéis de imóveis") {
                        RentalHistoryCaption(receipts: prepared.rows.filter { $0.date <= prepared.input.dashboardTime }, estimate: prepared.rentEstimate, hidden: store.hideValues)
                    }
                }
                Section("Itens recebidos ou pagos") {
                    ForEach(prepared.rows) { receipt in
                        NavigationLink(value: JourneyRoute.receipt(receipt.id)) { ReceiptRow(receipt: receipt) }
                    }
                    if prepared.rows.isEmpty { Text("Nenhum registro neste mês. Confira a cobertura do extrato.") }
                }
            } else {
                ProgressView("Carregando os registros do mês…")
            }
        }.navigationTitle(month.formatted(.dateTime.month(.wide).year())).task(id: input) {
            guard let input, let dashboard = store.journey, prepared?.input != input else { return }
            let portfolio = store.canonicalPortfolio
            let data = await Task.detached(priority: .userInitiated) {
                let calendar = JourneyEngine.calendar
                let nextMonth = calendar.date(byAdding: .month, value: 1, to: input.month)!
                let rows = dashboard.receipts.filter { $0.received && $0.date >= input.month && $0.date < nextMonth }
                let summary = JourneyEngine.income(portfolio, scope: input.scope,
                                                   now: min(input.dashboardTime, nextMonth.addingTimeInterval(-1)))
                let properties = JourneyEngine.scoped(portfolio, input.scope).wealthState.properties
                let rentEstimate = JourneyEngine.contractRentByMonth(properties, now: input.dashboardTime)[input.month]
                return MonthData(input: input, rows: rows, summary: summary, rentEstimate: rentEstimate)
            }.value
            guard !Task.isCancelled else { return }
            prepared = data
        }
    }
}
struct ReceiptDetailView:View {
    @Environment(InvestStore.self) private var store
    let id:String
    @State private var nature:ReceiptNature = .unknown
    @State private var link=""
    @State private var saved=false
    private var receipt:IncomeReceipt? {(store.journey?.receipts ?? []).first{$0.id==id}}
    var body:some View {
        Form {
            if let receipt {
                Section("Registro") {Text(receipt.name).font(.headline);Text(receipt.amount.map(FinancialFormat.money) ?? "Valor não informado").font(.title2).moneyPrivacy(store.hideValues);Text(receipt.detail);Text(receipt.date.formatted(date:.complete,time:.omitted));Text(receipt.received ? "Realizado":"Previsto");FamilyOwnerCaption(key:id)}
                Section("Origem e classificação") {
                    Text(id.hasPrefix("movement:") ? "Movimentação importada da B3. O valor original é preservado.":"Lançamento manual.").font(.caption)
                    Picker("Natureza",selection:$nature) {ForEach(ReceiptNature.allCases,id:\.self) {Text($0.title).tag($0)}}
                    Picker("Ativo relacionado",selection:$link) {
                        Text("Sem vínculo confirmado").tag("")
                        Text("Ativo histórico / já vendido").tag("historic:"+id)
                        ForEach(store.journey?.wealth.assets ?? []) {asset in Text(asset.name).tag(asset.id)}
                    }
                    Text("Salário, aportes, amortizações e resgates de principal não são renda passiva. Marque ativo histórico para preservar o recebido sem atribuir taxa à carteira atual.").font(.caption)
                    Button("Salvar classificação") {saved=store.update {p in p.journeyState.receipts.removeAll{$0.id==id};p.journeyState.receipts.append(.init(id:id,nature:nature,assetID:link.isEmpty ? nil:link))}}
                    if saved {Text("Classificação salva. Confira novamente a cobertura do período.").font(.caption)}
                }
                if id.hasPrefix("entry:"),let e=store.portfolio.wealthState.entries.first(where:{"entry:"+$0.id.uuidString==id}) {NavigationLink("Editar lançamento manual") {WealthEntryEditor(kind:"Renda ou custo",entry:e)}}
                NavigationLink(value:JourneyRoute.importHistory) {Text("Histórico de importações")}
            } else {Text("Este registro não está mais disponível nesta visão. Ele pode ter sido removido ao desfazer uma importação.")}
        }.navigationTitle("Detalhe do recebimento").onAppear {if let r=receipt {nature=r.nature;link=r.assetID ?? ""}}
    }
}
