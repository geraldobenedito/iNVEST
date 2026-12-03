import SwiftUI
import InvestCore

struct PlanSimulationView: View {
    @Environment(InvestStore.self) private var store
    let base: StrategicPlanReport
    let portfolio: Portfolio

    @State private var draft = PlanScenario()
    @State private var state = PlanLocalState()
    @State private var ready = false
    @State private var output: (input: Input, report: StrategicPlanReport?)?
    @State private var eventEditor: EventEditor?
    @State private var deleteDraft = false
    @State private var showContribution = false
    @State private var chartMetric: StrategicChartMetric = .available
    @State private var selectedDate: Date?
    @State private var message: String?

    private struct EventEditor: Identifiable {
        var id = UUID()
        var event: PlanEvent?
        var assets: [PlanAsset]
    }

    private struct Input: Equatable {
        var file: URL?
        var scenario: PlanScenario
        var revision: Int
        var date: Date
        var retirement: RetirementSettings
    }

    private func stressDescription(_ stress: PlanStress) -> String {
        switch stress {
        case .vacancy: "Suspende os aluguéis por seis meses a partir da meta. Os custos do imóvel continuam."
        case .lowerReturn: "Reduz o retorno real anual em um ponto percentual durante todo o plano."
        case .lowerDistributions: "Reduz a capacidade de saque estimada do retorno por 12 meses a partir da meta. Os pagamentos programados seguem suas premissas."
        }
    }

    var body: some View {
        let file = store.planLocalFile
        let input = Input(file: file, scenario: projectionInput, revision: store.portfolioRevision, date: base.referenceDate, retirement: store.retirement.settings)
        let result = output.flatMap { $0.input == input ? $0.report : nil }
        Form {
            Section {
                Text("Experimente mudanças no aporte, no prazo e no uso dos bens. Salve as alternativas neste aparelho para comparar depois.")
                    .font(.subheadline)
            }
            if file == nil {
                Section { Text("Reconecte a conta da família para acessar as simulações deste aparelho.") }
            } else if !ready && message == nil {
                Section { ProgressView("Abrindo simulações…") }
            } else if store.hideValues {
                Section { Label("Valores ocultos. Exiba os valores para editar ou comparar cenários.", systemImage: "lock") }
            } else if ready {
                draftsSection
                Section("Quanto e quando") {
                    if showContribution || draft.monthlyExtra != 0 {
                        MoneyField("Aporte extra por mês até a meta", value: $draft.monthlyExtra)
                    } else {
                        Button { showContribution = true } label: { Label("Simular um aporte maior", systemImage: "plus.circle") }
                    }
                    Toggle("Mudar a data da meta", isOn: Binding(get: { draft.goal != nil }, set: {
                        draft.goal = $0 ? base.goalDate : nil
                    }))
                    if let goal = draft.goal {
                        DatePicker("Nova data da meta", selection: Binding(get: { draft.goal ?? goal }, set: { draft.goal = $0 }),
                                   in: goalDateRange, displayedComponents: .date)
                        if portfolio.family != nil {
                            Text("O novo prazo desloca as datas individuais futuras pelo mesmo número de meses.")
                                .font(.footnote).foregroundStyle(Theme.muted)
                        }
                    }
                }
                assetSection(result)
                Section("E se as condições mudarem?") {
                    Picker("Teste de resistência", selection: $draft.stress) {
                        Text("Sem teste").tag(Optional<PlanStress>.none)
                        Text("Seis meses sem aluguel").tag(Optional(PlanStress.vacancy))
                        Text("Retorno real 1 p.p. menor").tag(Optional(PlanStress.lowerReturn))
                        Text("Renda financeira 30% menor no início").tag(Optional(PlanStress.lowerDistributions))
                    }
                    if let stress = draft.stress {
                        Text(stressDescription(stress)).font(.footnote).foregroundStyle(Theme.muted)
                    }
                }
                Section {
                    Button { save(file, result: result) } label: { Label("Salvar rascunho", systemImage: "tray.and.arrow.down") }
                        .disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || result == nil)
                    if state.scenarios.contains(where: { $0.id == draft.id }) {
                        Button("Duplicar rascunho") {
                            draft.id = UUID()
                            draft.name += " (cópia)"
                            save(file, result: result)
                        }.disabled(result == nil)
                        Button("Excluir rascunho", role: .destructive) { deleteDraft = true }
                    }
                }
                if let result {
                    comparison(result)
                } else if output?.input != input {
                    Section { ProgressView("Calculando comparação…") }
                } else {
                    Section { Text("Confira o aporte e a data da meta. A data precisa caber no prazo do plano.") }
                }
            }
            if let message {
                Section { Text(message).font(.footnote) }
            }
        }
        .navigationTitle("Simular mudanças").navigationBarTitleDisplayMode(.inline)
        .task(id: file) { load(file) }
        .task(id: input) {
            guard file != nil else { return }
            // While typing, only the latest draft is worth projecting.
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            let projection = await buildStrategicPlan(portfolio, scenario: input.scenario,
                                                      now: input.date, estimateDate: false, retirement: input.retirement)
            if !Task.isCancelled { output = (input, projection) }
        }
        .sheet(item: $eventEditor) { edit in
            NavigationStack {
                PlanEventEditor(event: edit.event, assets: edit.assets, earliest: base.referenceDate,
                                latest: goalDateRange.upperBound) { event in
                    if let old = draft.events.firstIndex(where: { $0.id == event.id }) {
                        draft.events[old] = event
                    } else {
                        draft.events.append(event)
                    }
                }
            }
        }
        .confirmationDialog("Excluir este rascunho?", isPresented: $deleteDraft, titleVisibility: .visible) {
            Button("Excluir rascunho", role: .destructive) { remove(file) }
        }
    }

    private var projectionInput: PlanScenario {
        var input = draft
        input.name = ""
        return input
    }

    private var goalDateRange: ClosedRange<Date> {
        let first = JourneyEngine.monthStart(base.referenceDate)
        let last = base.periods.last?.date ?? first
        return first...Swift.max(first, JourneyEngine.calendar.dateInterval(of: .month, for: last)?.end.addingTimeInterval(-1) ?? last)
    }

    private var draftsSection: some View {
        Section("Rascunho") {
            TextField("Nome do cenário", text: $draft.name)
            if !state.scenarios.isEmpty {
                Menu {
                    ForEach(state.scenarios) { saved in Button(saved.name) { draft = saved; message = nil } }
                } label: { Label("Abrir rascunho salvo", systemImage: "folder").frame(minHeight: 44) }
            }
            if !draft.name.isEmpty || !draft.events.isEmpty || draft.goal != nil || draft.monthlyExtra > 0 || draft.stress != nil {
                Button("Novo rascunho") { draft = .init(); showContribution = false; message = nil }
            }
        }
    }

    private func assetSection(_ result: StrategicPlanReport?) -> some View {
        let used = Set(draft.events.map(\.assetID))
        let assets = base.assets.filter { !$0.eventKinds.isEmpty && $0.includedValue != nil }
        let properties = assets.filter { $0.group == .property && !used.contains($0.id) }
        let funds = assets.filter { $0.group == .locked && !used.contains($0.id) }
        return Section("Como usar seus bens") {
            ForEach(draft.events) { event in
                let asset = base.assets.first { $0.id == event.assetID }
                let invalid = result?.invalidEvents.contains(event.id) == true
                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        let options = assets.filter { !used.contains($0.id) || $0.id == event.assetID }
                        eventEditor = EventEditor(event: event, assets: options)
                    } label: {
                        Label(event.kind.title + " · " + (asset?.name ?? "Bem indisponível"), systemImage: "pencil")
                            .frame(minHeight: 44, alignment: .leading)
                    }.buttonStyle(.borderless)
                    Text(event.atGoal ? "Na data da meta" : planMonthTitle(event.date)).font(.footnote).foregroundStyle(Theme.muted)
                    if invalid {
                        Label("Revise o bem, a titularidade ou a data", systemImage: "exclamationmark.circle")
                            .font(.footnote).foregroundStyle(Theme.amber)
                    }
                    Button("Remover ação", role: .destructive) { draft.events.removeAll { $0.id == event.id } }
                        .buttonStyle(.borderless).frame(minHeight: 44)
                }
            }
            Button { eventEditor = EventEditor(assets: properties) } label: {
                Label("Alugar ou vender um imóvel", systemImage: "house")
            }.disabled(properties.isEmpty)
            Button { eventEditor = EventEditor(assets: funds) } label: {
                Label("Resgatar renda fixa ou receber previdência", systemImage: "banknote")
            }.disabled(funds.isEmpty)
            if assets.isEmpty {
                Text("As ações aparecem para os bens avaliados e elegíveis no plano. Confira a composição do plano.")
                    .font(.footnote)
            }
        }
    }

    private func comparison(_ result: StrategicPlanReport) -> some View {
        let original = base.goalDate
        return Section("Cenário atual x rascunho") {
            if !result.invalidEvents.isEmpty {
                Label("Revise as ações marcadas para comparar o rascunho inteiro.", systemImage: "exclamationmark.circle")
                    .foregroundStyle(Theme.amber)
            } else {
                if !result.issues.isEmpty {
                    Text("A comparação é parcial. Há dados ou condições da simulação a conferir.")
                        .font(.footnote).foregroundStyle(Theme.amber)
                    DisclosureGroup("Dados a conferir") {
                        ForEach(result.issues, id: \.self) { Text($0).font(.footnote) }
                    }
                }
                comparisonRows(title: "Na data original · " + planMonthTitle(original),
                               current: base.period(in: original), changed: result.period(in: original))
                if JourneyEngine.monthStart(result.goalDate) != JourneyEngine.monthStart(original) {
                    comparisonRows(title: "Na nova data · " + planMonthTitle(result.goalDate),
                                   current: base.period(in: result.goalDate), changed: result.goalPeriod)
                }
                if let shortage = result.firstShortfall {
                    Label("Primeiro mês sem cobertura no rascunho · " + planMonthTitle(shortage),
                          systemImage: "exclamationmark.circle").font(.subheadline).foregroundStyle(Theme.amber)
                } else if result.isOnTrack {
                    Label("Renda coberta no rascunho até o fim do plano", systemImage: "checkmark.circle")
                }
                Picker("Mostrar no gráfico", selection: $chartMetric) {
                    ForEach(StrategicChartMetric.allCases) { Text($0.rawValue).tag($0) }
                }
                StrategicPlanChart(report: result, comparison: base, metric: chartMetric,
                                   selection: selectedDate.flatMap { result.period(in: $0) }, pickedDate: $selectedDate)
                Text("Linha azul · rascunho. Linha tracejada · cenário atual. Valores em reais de hoje.")
                    .font(.footnote).foregroundStyle(Theme.muted)
            }
        }
    }

    @ViewBuilder private func comparisonRows(title: String, current: PlanPeriod?, changed: PlanPeriod?) -> some View {
        if let current, let changed {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.headline)
                PlanAmountRow(title: "Capital disponível atual", value: Decimal(current.available), hidden: store.hideValues)
                PlanAmountRow(title: "Capital disponível no rascunho", value: Decimal(changed.available), hidden: store.hideValues)
                PlanAmountRow(title: "Diferença no capital disponível", value: Decimal(changed.available - current.available), hidden: store.hideValues)
                PlanAmountRow(title: "Renda recorrente mensal no rascunho", value: Decimal(changed.recurringIncome), hidden: store.hideValues)
                PlanAmountRow(title: "Diferença na renda mensal", value: Decimal(changed.recurringIncome - current.recurringIncome), hidden: store.hideValues)
            }.padding(.vertical, 3)
        }
    }

    private func load(_ file: URL?) {
        ready = false; state = .init(); draft = .init(); message = nil
        guard let file else { return }
        do { state = try PlanLocalState.load(from: file); ready = true }
        catch { message = "Não foi possível abrir os rascunhos deste aparelho." }
    }

    private func save(_ file: URL?, result: StrategicPlanReport?) {
        guard let file, file == store.planLocalFile, result != nil,
              !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        do {
            state = try PlanLocalState.update(file) {
                $0.scenarios.removeAll { $0.id == draft.id }
                $0.scenarios.append(draft)
            }
            message = "Rascunho salvo neste aparelho."
        } catch { message = "Não foi possível salvar o rascunho." }
    }

    private func remove(_ file: URL?) {
        guard let file, file == store.planLocalFile else { return }
        do {
            state = try PlanLocalState.update(file) { $0.scenarios.removeAll { $0.id == draft.id } }
            draft = .init()
            message = "Rascunho excluído."
        } catch { message = "Não foi possível excluir o rascunho." }
    }
}

private struct PlanEventEditor: View {
    @Environment(\.dismiss) private var dismiss
    let event: PlanEvent?
    let assets: [PlanAsset]
    let earliest: Date
    let latest: Date
    let save: (PlanEvent) -> Void

    @State private var assetID = ""
    @State private var kind: PlanEventKind = .rent
    @State private var atGoal = true
    @State private var start = Date()
    @State private var hasEnd = false
    @State private var end = Date()
    @State private var amount = ""
    @State private var housingCost: Decimal = 0
    @State private var acknowledged = false
    @State private var initialized = false

    var body: some View {
        let asset = assets.first { $0.id == assetID }
        let supportsEnd = kind == .rent || kind == .pension
        let value = FinancialFormat.parse(amount)
        Form {
            Section("Qual bem você quer usar?") {
                Picker("Bem", selection: $assetID) {
                    Text("Escolha o bem").tag("")
                    ForEach(assets) { Text($0.name).tag($0.id) }
                }.pickerStyle(.menu).accessibilityIdentifier("plan-event-asset")
                if let asset {
                    if let value = asset.includedValue {
                        PlanAmountRow(title: "Parcela avaliada no plano", value: value, hidden: false)
                    }
                    if let date = asset.date {
                        Text("Avaliação em " + date.formatted(date: .numeric, time: .omitted)).font(.footnote)
                    }
                    if kind == .redemption, let maturity = asset.availability {
                        Text("Vencimento em " + maturity.formatted(date: .numeric, time: .omitted)).font(.footnote)
                    }
                }
            }
            if let asset {
                Section("O que vai mudar?") {
                    Picker("Ação", selection: $kind) {
                        ForEach(asset.eventKinds, id: \.self) { Text($0.title).tag($0) }
                    }
                    MoneyField(kind.amountTitle, text: $amount)
                    Text(kind.help).font(.footnote).foregroundStyle(Theme.muted)
                    if asset.isHome {
                        MoneyField("Custo adicional de moradia por mês", value: $housingCost)
                        Text("Informe apenas o custo extra que ainda não entrou na renda desejada nem nos custos recorrentes.")
                            .font(.footnote)
                    }
                }
                Section("Quando?") {
                    Toggle("Na data da meta", isOn: $atGoal)
                    if !atGoal {
                        DatePicker("Mês de início", selection: $start, in: earliest...latest, displayedComponents: .date)
                    }
                    if supportsEnd {
                        Toggle("Tem mês de término", isOn: $hasEnd)
                        if hasEnd {
                            DatePicker("Último mês do fluxo", selection: $end, in: earliest...latest, displayedComponents: .date)
                        }
                    }
                }
                if asset.isHome || kind == .redemption || kind == .pension {
                    Section {
                        Toggle(asset.isHome ? "Conferi como a mudança afeta minha moradia" : "Conferi a disponibilidade e as condições deste produto",
                               isOn: $acknowledged)
                    }
                }
            }
        }.navigationTitle(event == nil ? "Simular uso de um bem" : "Revisar ação")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Usar no cenário") {
                        guard let asset, let value else { return }
                        var updated = PlanEvent(assetID: asset.id, ownershipKey: asset.ownershipKey, kind: kind, date: start)
                        if let event { updated.id = event.id }
                        updated.atGoal = atGoal
                        updated.end = supportsEnd && hasEnd ? end : nil
                        updated.amount = value
                        updated.housingCost = asset.isHome ? housingCost : 0
                        save(updated)
                        dismiss()
                    }.disabled(asset == nil || value == nil || value.map { $0 < 0 } == true || housingCost < 0
                               || ((asset?.isHome == true || kind == .redemption || kind == .pension) && !acknowledged)
                               || (supportsEnd && hasEnd && !atGoal && JourneyEngine.monthStart(end) < JourneyEngine.monthStart(start)))
                }
            }
            .onAppear {
                guard !initialized else { return }
                let current = assets.first { $0.id == event?.assetID }
                assetID = current?.id ?? ""
                kind = event?.kind ?? .rent
                atGoal = event?.atGoal ?? true
                start = max(earliest, min(latest, event?.date ?? earliest))
                hasEnd = event?.end != nil
                end = max(earliest, min(latest, event?.end ?? earliest))
                amount = event.map { FinancialFormat.editable($0.amount) } ?? ""
                housingCost = event?.housingCost ?? 0
                initialized = true
            }
            .onChange(of: assetID) { _, id in
                guard let asset = assets.first(where: { $0.id == id }) else { return }
                if !asset.eventKinds.contains(kind), let first = asset.eventKinds.first { kind = first }
                acknowledged = false
            }
            .onChange(of: kind) { _, _ in acknowledged = false }
    }
}

private extension PlanEventKind {
    var title: String {
        switch self {
        case .rent: "Receber aluguel"
        case .sale: "Vender imóvel"
        case .redemption: "Resgatar investimento"
        case .pension: "Receber renda da previdência"
        }
    }

    var amountTitle: String {
        switch self {
        case .rent: "Aluguel mensal da parcela no plano"
        case .sale: "Valor líquido da venda"
        case .redemption: "Valor líquido do resgate"
        case .pension: "Renda mensal líquida da previdência"
        }
    }

    var help: String {
        switch self {
        case .rent: "Informe a receita mensal. Os custos recorrentes já cadastrados continuam na projeção."
        case .sale: "Informe o valor da parcela do plano depois da dívida vinculada, taxas e impostos. A projeção baixa o imóvel e a dívida vinculada, encerra seus fluxos e libera o valor líquido informado."
        case .redemption: "Use o valor líquido que poderá ser sacado na data, após taxas e impostos. O investimento sai dos recursos com restrição e o resgate passa ao capital disponível."
        case .pension: "Use o valor mensal após descontos. O saldo do produto é convertido no fluxo projetado. Informe o término se a renda tiver prazo definido."
        }
    }
}
