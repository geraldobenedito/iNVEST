import Charts
import InvestCore
import SwiftUI

struct FutureIncomeSimulatorView: View {
    @Environment(InvestStore.self) private var store
    @State private var draft = IncomeSimulation()
    @State private var calculation: Calculation?
    @State private var picked: Date?
    @State private var workspace: URL?
    @State private var loaded = false
    @State private var message: String?
    @State private var editor: Editor?

    @State private var step: Step = .capital

    private struct Editor: Identifiable {
        enum Kind { case newGroup, group, income }
        let kind: Kind
        let row: IncomeSimulation.Allocation
        var id: UUID { row.id }
    }

    private enum Step: Int, CaseIterable {
        case capital, allocation, income, result

        var title: String {
            switch self {
            case .capital: "Capital e data"
            case .allocation: "Distribuição"
            case .income: "Como o dinheiro chega"
            case .result: "Resultado"
            }
        }

        var guidance: String {
            switch self {
            case .capital: "Escolha quanto pretende ter investido e o mês em que quer começar a receber. A simulação parte desse valor na data escolhida, em reais de hoje."
            case .allocation: "Use a divisão que você já tem ou comece com todo o dinheiro em um só grupo."
            case .income: "Escolha de onde sairá o dinheiro que você pretende usar. Abra um grupo para informar como e quanto espera receber."
            case .result: "Veja de onde vem o dinheiro no mês selecionado e quanto ainda fica investido. Volte às etapas para comparar outras escolhas."
            }
        }
    }

    private var canAdvance: Bool {
        guard loaded else { return false }
        switch step {
        case .capital: return draft.capital.isFinite && draft.capital > 0 && draft.capital <= 1_000_000_000_000
        case .allocation:
            return draft.allocationTotal == 100 && draft.allocations.allSatisfy {
                $0.percent.isFinite && (0...100).contains($0.percent)
            }
        case .income: return draft.equityShock.isFinite && (0...100).contains(draft.equityShock)
        case .result: return false
        }
    }

    private struct Calculation {
        let inputs: IncomeSimulation
        let base: IncomeSimulation.Result?
        let stressed: IncomeSimulation.Result?
    }

    private var result: IncomeSimulation.Result? {
        guard calculation?.inputs == draft else { return nil }
        return calculation?.base
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Etapa \(step.rawValue + 1) de \(Step.allCases.count) · \(step.title)")
                    .font(.subheadline.bold())
                    .accessibilityIdentifier("future-income-step")
                ProgressView(value: Double(step.rawValue + 1), total: Double(Step.allCases.count))
                    .tint(Theme.blue).accessibilityHidden(true)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading).background(Theme.background)

            Screen {
                Text(step.guidance).font(.subheadline).foregroundStyle(Theme.muted)
                switch step {
                case .capital: capitalCard
                case .allocation: allocationsCard
                case .income: incomeCard
                case .result: resultStep
                }
            }
            .id(step)
            .scrollDismissesKeyboard(.interactively)

            HStack(spacing: 12) {
                if let previous = Step(rawValue: step.rawValue - 1) {
                    Button("Voltar") { move(to: previous) }
                        .buttonStyle(.bordered).frame(minHeight: 44)
                }
                Spacer()
                if let next = Step(rawValue: step.rawValue + 1) {
                    Button(step == .income ? "Ver resultado" : "Continuar") { move(to: next) }
                        .buttonStyle(.borderedProminent).frame(minHeight: 44)
                        .disabled(!canAdvance)
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 8)
            .background(Theme.background)
        }
        .navigationTitle("Simular renda futura").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editor) { item in
            switch item.kind {
            case .newGroup, .group:
                AllocationGroupEditor(row: item.row, canRemove: item.kind == .group,
                                      capital: draft.capital, availableShare: max(0, 100 - draft.allocationTotal
                                            + (item.kind == .group ? item.row.percent : 0)),
                                      onSave: saveGroup, onRemove: { draft.allocations.removeAll { $0.id == item.id } })
            case .income:
                IncomeAssumptionsEditor(row: item.row, start: draft.start,
                                        amount: draft.capital * item.row.percent / 100,
                                        reference: store.incomeInsights?.paymentReferences[item.row.exposure], onSave: saveGroup)
            }
        }
        .task {
            guard !loaded else { return }
            store.scheduleJourney()
            workspace = store.retirementLocalFile
            if let saved = store.retirement.simulation { draft = saved }
            else if let report = store.strategicPlan { draft.start = report.goalDate }
            loaded = true
        }
        .onChange(of: store.retirementLocalFile) { _, next in
            if loaded && next != workspace {
                editor = nil
                draft = store.retirement.simulation ?? .init()
                workspace = next
                move(to: .capital)
            }
        }
        .task(id: step == .result ? draft : nil) {
            guard step == .result else { return }
            let inputs = draft
            guard calculation?.inputs != inputs else { return }
            do { try await Task.sleep(for: .milliseconds(150)) }
            catch { return }
            let worker = Task.detached(priority: .userInitiated) {
                var base = inputs
                base.equityShock = 0
                return Calculation(inputs: inputs, base: base.calculate(),
                                   stressed: inputs.equityShock > 0 ? inputs.calculate() : nil)
            }
            let output = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            if !Task.isCancelled && draft == inputs { calculation = output }
        }
    }

    private func move(to next: Step) {
        picked = nil
        message = nil
        step = next
    }

    @ViewBuilder private var resultStep: some View {
        if let result {
            output(result)
            Button {
                message = store.saveRetirement(workspace) { $0.simulation = draft }
                    ? "Simulação salva neste aparelho." : "Não foi possível salvar a simulação."
            } label: {
                Label("Salvar simulação", systemImage: "tray.and.arrow.down")
            }
            .buttonStyle(ActionSurfaceStyle())
            if let message { Text(message).font(.subheadline) }
        } else if calculation?.inputs == draft {
            Text("Confira os valores e percentuais do cenário nas etapas anteriores.").font(.subheadline)
        } else {
            ProgressView("Calculando cenário…")
        }
    }

    private var capitalCard: some View {
        Card {
            SectionHeading(title: "Capital e data de início", caption: "Valores em poder de compra de hoje")
            MoneyField("Quanto pretende ter investido", value: $draft.capital)
            DatePicker("Início da renda", selection: $draft.start,
                       in: min(draft.start, JourneyEngine.monthStart(Date()))..., displayedComponents: .date)
            if let report = store.strategicPlan, let first = report.periods.first {
                Button("Usar capital disponível hoje") { draft.capital = Decimal(first.available) }
                    .buttonStyle(ActionSurfaceStyle())
                if let point = report.period(in: draft.start) {
                    Button("Usar capital projetado na data") { draft.capital = Decimal(point.available) }
                        .buttonStyle(ActionSurfaceStyle())
                }
            }
        }
    }

    private var allocationsCard: some View {
        let actual = store.incomeInsights?.investableExposure.filter { $0.amount > 0 } ?? []
        let difference = 100 - draft.allocationTotal
        return Card {
            SectionHeading(title: "Onde o dinheiro vai ficar?")
            if draft.allocations.isEmpty {
                if !actual.isEmpty {
                    Button {
                        useCurrent(actual)
                    } label: {
                        Label("Usar a divisão da minha carteira", systemImage: "chart.pie")
                    }.buttonStyle(ActionSurfaceStyle())
                    Text("O app mantém a proporção dos seus investimentos avaliados e aplica ao valor da simulação.")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
                Button {
                    editor = .init(kind: .newGroup, row: .init(name: "", percent: 100))
                } label: {
                    Label("Começar com um grupo", systemImage: "plus.circle")
                }.buttonStyle(ActionSurfaceStyle())
                Text("Todo o valor começa nesse grupo. Você pode dividir depois.")
                    .font(.caption).foregroundStyle(Theme.muted)
            } else {
                ProgressView(value: clampedAllocation, total: 100).tint(Theme.blue).accessibilityHidden(true)
                if difference == 0 {
                    Label("Todo o valor foi dividido", systemImage: "checkmark.circle")
                        .font(.subheadline.weight(.medium)).foregroundStyle(Theme.blue)
                } else {
                    Text((difference > 0 ? "Ainda falta distribuir " : "Reduza a soma em ")
                         + FinancialFormat.number(abs(difference), digits: 2) + "%.")
                        .font(.subheadline).foregroundStyle(Theme.amber)
                }
                ForEach(draft.allocations) { row in
                    let share = FinancialFormat.number(row.percent, digits: 2) + "% do valor"
                    let amount = FinancialFormat.money(draft.capital * row.percent / 100)
                    groupRow(row.name, detail: store.hideValues ? "Valores ocultos" : share + " · " + amount) {
                        editor = .init(kind: .group, row: row)
                    }
                }
                Button {
                    editor = .init(kind: .newGroup, row: .init(name: "", percent: max(0, difference)))
                } label: {
                    Label("Adicionar grupo", systemImage: "plus.circle")
                }.buttonStyle(ActionSurfaceStyle()).disabled(draft.allocations.count >= 32)
                if draft.allocations.count > 1 {
                    Button("Dividir igualmente entre os grupos", action: divideEqually)
                        .buttonStyle(ActionSurfaceStyle())
                }
                if !actual.isEmpty {
                    DisclosureGroup("Comparar com a carteira atual") {
                        allocationComparison(actual)
                    }
                }
            }
        }
    }

    private var clampedAllocation: Double {
        min(100, max(0, FinancialFormat.double(draft.allocationTotal)))
    }

    private func groupRow(_ title: String, detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).foregroundStyle(Theme.ink)
                    Text(detail).font(.caption).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.bold()).accessibilityHidden(true)
            }
        }.buttonStyle(ActionSurfaceStyle()).accessibilityLabel(title).accessibilityValue(detail)
    }

    private func saveGroup(_ row: IncomeSimulation.Allocation) {
        if let index = draft.allocations.firstIndex(where: { $0.id == row.id }) {
            draft.allocations[index] = row
        } else {
            draft.allocations.append(row)
        }
    }

    private func divideEqually() {
        let count = draft.allocations.count
        let hundredths = 10_000 / count
        let remainder = 10_000 % count
        for index in draft.allocations.indices {
            draft.allocations[index].percent = Decimal(hundredths + (index < remainder ? 1 : 0)) / 100
        }
    }

    private var incomeCard: some View {
        VStack(alignment: .leading, spacing: 20) {
            Card {
                SectionHeading(title: "De onde virá a renda?")
                ForEach(draft.allocations.filter { $0.percent > 0 }) { row in
                    let amount = draft.capital * row.percent / 100
                    groupRow(row.name, detail: incomeDescription(row, amount: amount)) {
                        editor = .init(kind: .income, row: row)
                    }
                }
                if draft.allocations.allSatisfy({ $0.percent == 0 || $0.method == .accumulation }) {
                    Text("Se deixar todos os grupos investidos, a renda disponível será de R$ 0 por mês.")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
            }
            Card {
                DisclosureGroup("Simular uma queda na bolsa (opcional)") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Com 0%, você vê o cenário base. Se testar 20%, o app compara esse cenário com outro onde as ações começam valendo 20% menos.")
                            .font(.caption)
                        percentField("Queda nas ações (%)", value: $draft.equityShock)
                    }.padding(.top, 6)
                }.frame(minHeight: 44)
            }
        }
    }

    private func incomeDescription(_ row: IncomeSimulation.Allocation, amount: Decimal) -> String {
        let title = row.method.simpleTitle
        let estimate: Decimal?
        switch row.method {
        case .accumulation: return title + " · sem renda mensal"
        case .retirementBond, .educationBond:
            estimate = row.conversion == nil ? nil : row.estimatedInstallment(for: amount)
        case .distributions, .withdrawals:
            estimate = row.annualCashPercent.map { amount * $0 / 1200 * (1 - row.reinvestPercent / 100) }
        }
        guard let estimate else { return title + " · falta informar o valor" }
        return store.hideValues ? title : title + " · " + FinancialFormat.money(estimate) + "/mês"
    }

    private func allocationComparison(_ actual: [PortfolioIncomeInsights.Exposure]) -> some View {
        let total = actual.reduce(0) { $0 + $1.amount }
        let held = Dictionary(uniqueKeysWithValues: actual.map { ($0.id, $0.amount) })
        let desired = Dictionary(grouping: draft.allocations, by: \.exposure)
            .mapValues { $0.map(\.percent).reduce(0, +) }
        return VStack(alignment: .leading, spacing: 10) {
            Text("Posições conhecidas da visão atual, após a reserva vinculada. Caixa e imóveis físicos ficam no patrimônio.")
                .font(.caption)
            if let name = store.selectedPersonName { Text("Carteira de " + name).font(.caption) }
            if actual.contains(where: { $0.missing > 0 }) { Text("Há posições sem avaliação.").font(.caption) }
            ForEach(InvestmentExposure.allCases.filter { held[$0] != nil || desired[$0] != nil }) { exposure in
                let current = total > 0 ? (held[exposure] ?? 0) / total * 100 : 0
                let target = desired[exposure] ?? 0
                VStack(alignment: .leading, spacing: 4) {
                    Text(exposure.title).font(.subheadline.weight(.semibold))
                    if total > 0 {
                        Text("Atual " + FinancialFormat.number(current, digits: 1) + "% · Cenário "
                             + FinancialFormat.number(target, digits: 1) + "% · Diferença "
                             + FinancialFormat.number(target - current, digits: 1) + " p.p.")
                        .font(.caption).moneyPrivacy(store.hideValues)
                    } else { Text("Valores atuais a conferir").font(.caption) }
                }
            }
        }.padding(.top, 8)
    }

    private func useCurrent(_ exposures: [PortfolioIncomeInsights.Exposure]) {
        let valued = exposures.filter { $0.amount > 0 }
        let total = valued.reduce(0) { $0 + $1.amount }
        guard total > 0 else { return }
        var allocated: Decimal = 0
        draft.allocations = valued.enumerated().map { index, item in
            var ratio = item.amount / total * 100
            var rounded = Decimal.zero
            NSDecimalRound(&rounded, &ratio, 2, .down)
            let weight = index == valued.count - 1 ? 100 - allocated : rounded
            allocated += weight
            return .init(name: item.id.title, exposure: item.id, percent: weight)
        }
    }

    private func chartPoints(_ result: IncomeSimulation.Result) -> [IncomeSimulation.Month] {
        result.months.enumerated().filter {
            $0.offset < 12 || $0.offset.isMultiple(of: 12) || $0.offset == result.months.count - 1
                || ($0.offset > 0 && ($0.element.installments != result.months[$0.offset - 1].installments
                  || ($0.element.withdrawals == 0) != (result.months[$0.offset - 1].withdrawals == 0)))
        }.map(\.element)
    }

    private func output(_ result: IncomeSimulation.Result) -> some View {
        let chosen = picked.map(JourneyEngine.monthStart)
        let month = result.months.first { $0.date == chosen } ?? result.months.first
        let stress = calculation?.stressed?.months.first { $0.date == month?.date }
        let basePoints = chartPoints(result)
        let hasKnownIncome = result.missing.count < draft.allocations.filter { $0.percent > 0 }.count
        return Card {
            SectionHeading(title: result.missing.isEmpty ? "Quanto este cenário pode pagar" : "Estimativa parcial",
                           caption: month.map { planMonthTitle($0.date) + " · Em reais de hoje" })
            if let month, hasKnownIncome {
                Text(FinancialFormat.money(month.total) + " / mês").font(.title.bold()).moneyPrivacy(store.hideValues)
                    .accessibilityIdentifier("future-income-result")
                PlanAmountRow(title: "Proventos disponíveis", value: month.distributions, hidden: store.hideValues)
                PlanAmountRow(title: "Parcelas de títulos", value: month.installments, hidden: store.hideValues)
                PlanAmountRow(title: "Vendas de ativos", value: month.withdrawals, hidden: store.hideValues)
                PlanAmountRow(title: "Saldo financeiro simulado", value: month.balance, hidden: store.hideValues)
                if let stress {
                    PlanAmountRow(title: "Renda no mesmo mês após o choque", value: stress.total, hidden: store.hideValues)
                    PlanAmountRow(title: "Saldo após o choque", value: stress.balance, hidden: store.hideValues)
                }
            }
            if !result.missing.isEmpty {
                Text("Complete as premissas de " + result.missing.joined(separator: ", ") + ".")
                    .font(.caption).foregroundStyle(Theme.amber)
            }
            if hasKnownIncome && !store.hideValues && !basePoints.isEmpty {
                Chart {
                    ForEach(basePoints) { point in
                        LineMark(x: .value("Mês", point.date), y: .value("Renda", FinancialFormat.double(point.total)),
                                 series: .value("Cenário", "Base"))
                            .interpolationMethod(.stepEnd).foregroundStyle(Theme.blue)
                    }
                    if let stressed = calculation?.stressed {
                        ForEach(chartPoints(stressed)) { point in
                            LineMark(x: .value("Mês", point.date), y: .value("Renda", FinancialFormat.double(point.total)),
                                     series: .value("Cenário", "Após o choque"))
                                .interpolationMethod(.stepEnd).foregroundStyle(Theme.amber)
                                .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 4]))
                        }
                    }
                }
                .chartXSelection(value: $picked)
                .frame(height: 150)
                if stress != nil {
                    Text("Linha azul contínua · base. Linha tracejada · após o choque.").font(.caption)
                }
                Picker("Mês em detalhe", selection: $picked) {
                    Text("Primeiro mês").tag(nil as Date?)
                    ForEach(basePoints.dropFirst()) { point in
                        Text(planMonthTitle(point.date)).tag(Optional(point.date))
                    }
                }
            }
            DisclosureGroup("Ver cálculo do primeiro mês") {
                ForEach(draft.allocations) { row in
                    if let value = result.firstMonthByAllocation[row.id] {
                        PlanAmountRow(title: row.name, value: value, hidden: store.hideValues)
                    }
                }
            }
            Text("Cenário ilustrativo. Vendas e parcelas consomem capital. O saldo das parcelas usa amortização proporcional da base simulada.")
                .font(.caption).foregroundStyle(Theme.muted)
        }
    }
}

private struct AllocationGroupEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var row: IncomeSimulation.Allocation
    let canRemove: Bool
    let capital: Decimal
    let availableShare: Decimal
    let onSave: (IncomeSimulation.Allocation) -> Void
    let onRemove: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Tipo de investimento") {
                    Picker("Tipo", selection: $row.exposure) {
                        ForEach(InvestmentExposure.allCases) { Text($0.title).tag($0) }
                    }
                    .onChange(of: row.exposure) { previous, _ in
                        if row.name == previous.title || (previous == .other && row.name == "Meu investimento") {
                            row.name = ""
                        }
                    }
                    DisclosureGroup("Dar um nome ao grupo (opcional)") {
                        TextField("Nome do grupo", text: $row.name)
                    }
                }
                Section {
                    Menu {
                        Button("Todo o valor") { row.percent = 100 }
                        Button("Metade") { row.percent = 50 }
                        Button("Um quarto") { row.percent = 25 }
                        if availableShare > 0 && availableShare < 100 {
                            Button("Usar o que falta dividir") { row.percent = availableShare }
                        }
                    } label: {
                        Label("Escolher uma parte do dinheiro", systemImage: "chart.pie")
                            .frame(minHeight: 44)
                    }
                    LabeledContent("Valor neste grupo", value: FinancialFormat.money(capital * row.percent / 100))
                    DisclosureGroup("Digitar uma porcentagem") {
                        percentField("Parte do dinheiro (%)", value: $row.percent)
                    }.frame(minHeight: 44)
                } header: {
                    Text("Quanto do dinheiro fica aqui?")
                } footer: {
                    Text("Este grupo fica com \(FinancialFormat.number(row.percent))% do dinheiro da simulação. Quanto maior a parte, maior o valor sobre o qual o app estima os pagamentos.")
                }
                if canRemove {
                    Section {
                        Button("Remover grupo", role: .destructive) { onRemove(); dismiss() }
                    }
                }
            }
            .navigationTitle(canRemove ? "Editar grupo" : "Adicionar grupo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") {
                        row.name = row.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        if row.name.isEmpty { row.name = row.exposure == .other ? "Meu investimento" : row.exposure.title }
                        onSave(row)
                        dismiss()
                    }.disabled(!row.percent.isFinite || !(0...100).contains(row.percent))
                }
            }
        }
    }
}

private struct IncomeAssumptionsEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var row: IncomeSimulation.Allocation
    let start: Date
    let amount: Decimal
    let reference: PortfolioIncomeInsights.PaymentReference?
    let onSave: (IncomeSimulation.Allocation) -> Void

    private typealias Method = IncomeSimulation.Method
    private var bond: Bool { row.method.isTreasury }
    private var options: [Method] {
        Method.allCases.filter { !$0.isTreasury || row.exposure == .brazilFixedIncome || $0 == row.method }
    }
    private var method: Binding<Method> {
        Binding(get: { row.method }, set: { choice in
            if row.method != choice {
                row.method = choice
                row.annualCashPercent = nil
                row.reinvestPercent = 0
                if choice.isTreasury && row.conversion == nil { row.conversion = start }
            }
        })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("O que você quer fazer?", selection: method) {
                        ForEach(options) { Text($0.simpleTitle).tag($0) }
                    }.pickerStyle(.inline)
                } footer: {
                    Text(row.method.explanation)
                }
                if bond {
                    Section {
                        DatePicker("Primeira parcela", selection: Binding(get: { row.conversion ?? start },
                                   set: { row.conversion = $0 }), displayedComponents: .date)
                        optionalMoney("Valor total que espera receber por mês", value: bondAmount)
                        Link(destination: treasuryURL) {
                            Label("Consultar simulador do Tesouro Direto", systemImage: "arrow.up.right.square")
                                .frame(minHeight: 44)
                        }
                    } header: {
                        Text("Pagamento do Tesouro")
                    } footer: {
                        Text("A primeira parcela define o mês em que a renda começa. Use o valor líquido mensal do título e do prazo que você escolheu, em reais de hoje.")
                    }
                } else if row.method != .accumulation {
                    Section {
                        optionalMoney(row.method == .withdrawals ? "Quanto espera vender por mês?" : "Quanto espera receber por mês?",
                                      value: monthlyCash)
                        if row.method == .distributions {
                            paymentReference
                        } else {
                            Menu {
                                ForEach([10, 20, 30], id: \.self) { years in
                                    Button("Dividir em \(years) anos") { row.annualCashPercent = 100 / Decimal(years) }
                                }
                            } label: {
                                Label("Calcular pelo tempo de uso", systemImage: "calendar")
                                    .frame(minHeight: 44)
                            }
                            Text("O app divide o saldo deste grupo pelos meses escolhidos. Com crescimento real de 0%, o saldo dura esse prazo.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } footer: {
                        Text(row.method == .withdrawals ? "Informe quanto pretende sacar vendendo este investimento no primeiro mês."
                             : "Informe quanto espera que este grupo pague no primeiro mês, já descontados taxas e impostos.")
                        if let rate = row.annualCashPercent, !(0...100).contains(rate) {
                            Text("Nesta simulação, o valor mensal pode chegar a " + FinancialFormat.money(amount / 12) + ".")
                                .foregroundStyle(Theme.amber)
                        }
                    }
                }
                if !bond {
                    Section {
                        DisclosureGroup("Ajustes opcionais") {
                            TextField("Crescimento acima da inflação (% ao ano)", value: $row.annualRealGrowthPercent,
                                      format: .number.locale(FinancialFormat.brazil))
                                .keyboardType(.numbersAndPunctuation).frame(minHeight: 44)
                            Text("O padrão é 0% ao ano acima da inflação. Isso mantém o poder de compra do saldo antes dos pagamentos e das vendas. Por exemplo, 2% de crescimento real transforma R$ 10.000 em R$ 10.200 após um ano.")
                                .font(.caption)
                            if row.method == .distributions {
                                percentField("Parte dos pagamentos que será reinvestida (%)", value: $row.reinvestPercent)
                                Text("O padrão é 0% reinvestido, então o pagamento inteiro fica disponível. Se receber R$ 100 e reinvestir 25%, ficam R$ 75 para gastar e R$ 25 voltam para os investimentos.").font(.caption)
                            }
                        }.frame(minHeight: 44)
                    }
                }
            }
            .navigationTitle(row.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") {
                        if bond && row.conversion == nil { row.conversion = start }
                        onSave(row)
                        dismiss()
                    }.disabled(amountNotSupported)
                }
            }
        }
    }

    @ViewBuilder private var paymentReference: some View {
        if let reference {
            let monthly = reference.monthlyAmount(for: amount)
            Button {
                row.annualCashPercent = reference.annualPercent
            } label: {
                Label("Usar histórico do grupo · " + FinancialFormat.money(monthly) + "/mês", systemImage: "clock.arrow.circlepath")
                    .frame(minHeight: 44)
            }
            .accessibilityIdentifier("use-income-history")
            Text((reference.isPartial ? "Histórico parcial da carteira" : "Histórico da carteira")
                 + " · " + reference.period.start.formatted(date: .numeric, time: .omitted)
                 + " a " + reference.period.end.formatted(date: .numeric, time: .omitted)
                 + ". O app divide os pagamentos registrados pelo valor atual dos papéis do grupo e aplica essa proporção ao saldo simulado.")
                .font(.caption).foregroundStyle(.secondary)
        } else {
            Text("A média mensal aparece aqui quando houver pagamentos vinculados aos papéis deste grupo. Você pode usar a média mensal do seu extrato e ajustá-la ao valor que está simulando.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var treasuryURL: URL {
        row.method == .retirementBond
            ? URL(string: "https://www.tesourodireto.com.br/produtos/titulos/renda-mais")!
            : URL(string: "https://www.tesourodireto.com.br/educamais/")!
    }

    private var amountNotSupported: Bool {
        if bond { return row.monthlyInstallment.map { !$0.isFinite || $0 <= 0 } ?? false }
        let rate = row.method == .accumulation ? 0 : row.annualCashPercent ?? 0
        return !rate.isFinite || !(0...100).contains(rate)
            || !row.annualRealGrowthPercent.isFinite || !(-99...50).contains(row.annualRealGrowthPercent)
            || !row.reinvestPercent.isFinite || !(0...100).contains(row.reinvestPercent)
    }

    private var monthlyCash: Binding<Decimal?> {
        Binding(get: { row.annualCashPercent.map { amount * $0 / 1200 } },
                set: { cash in row.annualCashPercent = cash.map { $0 * 1200 / amount } })
    }

    private var bondAmount: Binding<Decimal?> {
        Binding(get: { row.estimatedInstallment(for: amount) }, set: { value in
            row.monthlyInstallment = value
            row.unitPrice = nil
            row.netInstallmentPerUnit = nil
        })
    }

    private func optionalMoney(_ label: String, value: Binding<Decimal?>) -> some View {
        MoneyField(label, text: Binding(get: { value.wrappedValue.map(FinancialFormat.editable) ?? "" },
                                       set: { value.wrappedValue = FinancialFormat.parse($0) }))
    }
}

private extension IncomeSimulation.Method {
    var isTreasury: Bool { self == .retirementBond || self == .educationBond }

    var simpleTitle: String {
        switch self {
        case .accumulation: "Deixar investido"
        case .distributions: "Receber pagamentos"
        case .withdrawals: "Vender uma parte"
        case .retirementBond: "Parcelas do Tesouro RendA+"
        case .educationBond: "Parcelas do Tesouro Educa+"
        }
    }

    var explanation: String {
        switch self {
        case .accumulation: "O dinheiro fica aplicado e pode se valorizar. Este grupo fica sem renda para gastar."
        case .distributions: "Use para dividendos, rendimentos de fundos imobiliários ou juros pagos pelo investimento. As cotas continuam aplicadas."
        case .withdrawals: "Você vende uma parte por mês. Isso reduz o dinheiro que continua investido."
        case .retirementBond: "O Tesouro RendA+ paga por 20 anos a partir da primeira parcela. Os pagamentos devolvem parte do dinheiro aplicado."
        case .educationBond: "O Tesouro Educa+ paga por 5 anos a partir da primeira parcela. Os pagamentos devolvem parte do dinheiro aplicado."
        }
    }
}

private func percentField(_ title: String, value: Binding<Decimal>) -> some View {
    VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.caption).foregroundStyle(Theme.muted)
        TextField(title, value: value, format: .number.locale(FinancialFormat.brazil))
            .keyboardType(.decimalPad).frame(minHeight: 44)
    }
}
