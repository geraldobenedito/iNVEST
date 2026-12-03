import InvestCore
import SwiftUI

struct RetirementPaymentsView: View {
    @Environment(InvestStore.self) private var store

    var body: some View {
        List {
            Section {
                Text("Confirme a série e a fonte para ver quando cada pagamento entra no caixa.")
            }
            let positions = store.portfolio.positions.filter {
                let pattern = PaymentPattern.detect($0)
                return pattern.installments != nil || pattern == .coupon || pattern == .maturity
            }
            if positions.isEmpty {
                ContentUnavailableView("Nenhum título identificado", systemImage: "calendar",
                                       description: Text("Importe ou cadastre um título para configurar seu calendário."))
            }
            ForEach(positions) { position in
                NavigationLink {
                    PositionPaymentEditor(position: position)
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(position.name)
                        Text(PaymentPattern.detect(position).title)
                            .font(.caption).foregroundStyle(Theme.muted)
                    }
                    .frame(minHeight: 44)
                }
            }
        }
        .navigationTitle("Parcelas e cupons").navigationBarTitleDisplayMode(.inline)
    }
}

struct PositionPaymentEditor: View {
    @Environment(InvestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let position: Position
    @State private var workspace: URL?
    @State private var loaded = false
    @State private var problem = false
    @State private var date = Date()
    @State private var reference = Date()
    @State private var source = ""
    @State private var gross = ""
    @State private var net = ""
    @State private var vni = ""
    @State private var useVNI = false
    @State private var include = true
    @State private var number = 1
    @State private var ownershipKey = ""

    private var pattern: PaymentPattern { PaymentPattern.detect(position) }
    private var id: String { "position:" + position.id }
    private var reserved: Bool { store.retirement.settings.reserve.contains(where: { $0.id == id && $0.amount > 0 }) }
    private var kind: FinancialPaymentKind {
        if pattern.installments != nil { return .amortization }
        return pattern == .coupon ? .coupon : .redemption
    }

    private var draft: PositionPayment {
        .init(id: id, ownershipKey: ownershipKey, first: date, kind: kind,
              interval: pattern == .coupon ? 6 : 1, count: pattern.installments ?? number,
              grossPerUnit: useVNI ? nil : FinancialFormat.parse(gross), netPerUnit: FinancialFormat.parse(net),
              integralNominalValue: useVNI ? FinancialFormat.parse(vni) : nil,
              source: source, reference: reference, useForRetirement: include)
    }

    var body: some View {
        Form {
            Section(position.name) {
                Text(pattern.title)
                if reserved {
                    Label("Este recurso integra a reserva. Revise a reserva antes de programar seu pagamento.",
                          systemImage: "shield")
                        .font(.subheadline)
                }
                if position.brokerage?.quantityIsReported == false || position.quantity <= 0 {
                    Label("Confira a quantidade de títulos antes de programar o fluxo.", systemImage: "exclamationmark.circle")
                }
                DatePicker(kind == .amortization ? "Primeira parcela da série" : "Primeiro pagamento", selection: $date,
                           displayedComponents: .date)
                if kind == .coupon { Stepper("\(number) cupons semestrais", value: $number, in: 1...120) }
                if kind == .amortization {
                    Toggle("Calcular bruto pelo valor nominal integral (VNI)", isOn: $useVNI)
                }
                if useVNI {
                    MoneyField("VNI por título na data de referência", text: $vni)
                    Text("O cálculo aplica a fração de amortização oficial em reais da data informada. O último pagamento ajusta o arredondamento.")
                        .font(.caption)
                } else {
                    MoneyField("Bruto por título · opcional", text: $gross)
                }
                MoneyField("Líquido por título · opcional", text: $net)
                DatePicker("Data de referência", selection: $reference, in: ...Date(), displayedComponents: .date)
                TextField("Fonte, por exemplo, extrato do Tesouro", text: $source)
                Toggle("Usar no plano de aposentadoria", isOn: $include)
                Text("Informe valores por título inteiro. O app aplica a quantidade da carteira. Para ajudar a financiar a meta, use um valor líquido estimado. As configurações ficam neste aparelho.")
                    .font(.caption)
            }
            if let value = draft.grossUnit(at: 0), draft.isValid {
                Section("Prévia") {
                    PlanAmountRow(title: "Bruto da primeira parcela nesta posição", value: value * position.quantity, hidden: store.hideValues)
                }
            }
            Section {
                Button("Salvar calendário") {
                    if !store.saveRetirement(workspace, { state in
                        state.settings.payments.removeAll { $0.id == id }
                        state.settings.payments.append(draft)
                    }) { problem = true }
                    else { dismiss() }
                }
                .frame(minHeight: 44)
                .disabled(!loaded || !draft.isValid || store.retirementReadError ||
                          position.quantity <= 0 || position.brokerage?.quantityIsReported == false || reserved)
                if store.retirement.settings.payments.contains(where: { $0.id == id }) {
                    Button("Remover programação", role: .destructive) {
                        if store.saveRetirement(workspace, { $0.settings.payments.removeAll { $0.id == id } }) { dismiss() }
                        else { problem = true }
                    }.frame(minHeight: 44)
                }
            }
        }
        .navigationTitle("Programar pagamento").navigationBarTitleDisplayMode(.inline)
        .task {
            guard !loaded else { return }
            store.scheduleJourney()
            workspace = store.retirementLocalFile
            ownershipKey = StrategicPlanEngine.ownershipKey(store.canonicalPortfolio, assetID: id)
            if let existing = store.retirement.settings.payments.first(where: { $0.id == id && $0.ownershipKey == ownershipKey }) {
                date = existing.first; reference = existing.reference; source = existing.source
                number = existing.count; include = existing.useForRetirement
                gross = existing.grossPerUnit.map(FinancialFormat.editable) ?? ""
                net = existing.netPerUnit.map(FinancialFormat.editable) ?? ""
                vni = existing.integralNominalValue.map(FinancialFormat.editable) ?? ""
                useVNI = existing.integralNominalValue != nil
            } else {
                date = PaymentPattern.suggestedConversion(position) ?? (kind == .redemption ? position.maturity : nil) ?? Date()
                include = pattern != .education
            }
            loaded = true
        }
        .onChange(of: store.retirementLocalFile) { _, next in if loaded && next != workspace { dismiss() } }
        .alert("Não foi possível salvar o calendário", isPresented: $problem) {
            Button("Entendi", role: .cancel) {}
        } message: {
            Text("Confira se a carteira e o titular continuam disponíveis e tente novamente.")
        }
    }
}

struct EmergencyReserveView: View {
    @Environment(InvestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var workspace: URL?
    @State private var assets: [PlanAsset] = []
    @State private var months = 6
    @State private var expense = ""
    @State private var entries: [String: ReserveAllocation] = [:]
    @State private var selected: String?
    @State private var amount = ""
    @State private var liquid = false
    @State private var failed = false
    @State private var loaded = false

    private var settings: RetirementSettings {
        var value = store.retirement.settings
        value.essentialExpenses = FinancialFormat.parse(expense)
        value.reserveMonths = months
        value.reserve = entries.values.sorted { $0.id < $1.id }
        return value
    }

    var body: some View {
        Form {
            Section("Meta da reserva") {
                MoneyField("Despesas essenciais por mês", text: $expense)
                Stepper("\(months) meses", value: $months, in: 1...24)
                if let goal = settings.reserveTarget, goal > 0 {
                    PlanAmountRow(title: "Valor necessário", value: goal, hidden: store.hideValues)
                }
            }
            Section("Recursos separados") {
                let valid = RetirementIncomeEngine.reserveAmounts(settings, assets: assets, onlyInPlan: false)
                let total = valid.values.reduce(0, +)
                PlanAmountRow(title: "Saldo confirmado", value: total, hidden: store.hideValues)
                if let expense = settings.essentialExpenses, expense > 0 {
                    Text(FinancialFormat.number(total / expense, digits: 1) + " meses cobertos")
                        .moneyPrivacy(store.hideValues)
                    PlanAmountRow(title: "Falta separar", value: max(0, (settings.reserveTarget ?? 0) - total), hidden: store.hideValues)
                }
                ForEach(settings.reserve) { entry in
                    let name = assets.first { $0.id == entry.id }?.name ?? "Recurso a conferir"
                    HStack {
                        VStack(alignment: .leading) {
                            Text(name)
                            if valid[entry.id] != entry.amount { Text("Saldo ou titularidade a conferir").font(.caption) }
                        }
                        Spacer()
                        Button("Remover", role: .destructive) { entries.removeValue(forKey: entry.id) }
                            .buttonStyle(.borderless)
                    }
                    .frame(minHeight: 44)
                }
            }
            Section("Separar parte de um saldo") {
                if !loaded { ProgressView("Conferindo recursos…") }
                Picker("Caixa ou aplicação", selection: $selected) {
                    Text("Escolha um recurso").tag(nil as String?)
                    ForEach(assets) { asset in Text(asset.name).tag(Optional(asset.id)) }
                }
                MoneyField("Valor a separar", text: $amount)
                Toggle("Confirmei que posso resgatar quando precisar", isOn: $liquid)
                Button("Separar para a reserva") {
                    if let asset = assets.first(where: { $0.id == selected }), let value = FinancialFormat.parse(amount),
                       liquid, value > 0, value <= asset.value ?? 0 {
                        entries[asset.id] = .init(id: asset.id, ownershipKey: asset.ownershipKey, amount: value)
                        amount = ""; selected = nil; liquid = false
                    }
                }
                .frame(minHeight: 44)
                .disabled(!liquid || selected == nil || (FinancialFormat.parse(amount) ?? 0) <= 0)
            }
            Button("Salvar reserva") {
                let config = settings
                if store.saveRetirement(workspace, { $0.settings = config }) { dismiss() }
                else { failed = true }
            }.frame(minHeight: 44)
                .disabled(!loaded || store.retirementReadError || (FinancialFormat.parse(expense) ?? 0) < 0)
        }
        .navigationTitle("Reserva de emergência").navigationBarTitleDisplayMode(.inline)
        .task(id: store.portfolioRevision) {
            store.scheduleJourney()
            if !loaded {
                workspace = store.retirementLocalFile
                let config = store.retirement.settings
                months = config.reserveMonths
                expense = config.essentialExpenses.map(FinancialFormat.editable) ?? ""
                entries = Dictionary(config.reserve.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            }
            let portfolio = store.canonicalPortfolio
            let worker = Task.detached(priority: .userInitiated) {
                let excluded = Set(portfolio.positions.filter {
                    let pattern = PaymentPattern.detect($0)
                    return pattern.installments != nil || pattern == .coupon
                }.map { "position:" + $0.id })
                return StrategicPlanEngine.assets(portfolio).filter {
                    ($0.id.hasPrefix("cash:") || $0.id.hasPrefix("position:")) &&
                    ($0.value ?? 0) > 0 && !excluded.contains($0.id)
                }
            }
            let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled else { return }
            let scheduled = Set(store.retirement.settings.payments.map(\.id))
            assets = result.filter { !scheduled.contains($0.id) }
            loaded = true
        }
        .onChange(of: selected) { _, _ in liquid = false }
        .onChange(of: store.retirementLocalFile) { _, next in if loaded && next != workspace { dismiss() } }
        .alert("Não foi possível salvar a reserva", isPresented: $failed) { Button("Entendi", role: .cancel) {} }
    }
}
