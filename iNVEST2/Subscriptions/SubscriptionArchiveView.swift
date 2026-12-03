import SwiftUI
import InvestCore

/// Saved data remains available even when StoreKit can't provide active access.
struct SubscriptionArchiveView: View {
    @Environment(InvestStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var scope: FamilyScope = .family
    @State private var export: URL?
    @State private var problem: String?

    var body: some View {
        List {
            if let loadError = store.loadError {
                Section {
                    Text(loadError)
                    Button("Tentar abrir novamente") { store.load() }
                }
            } else if !store.canReadSubscriptionArchive {
                Section("Conta iCloud") {
                    Text("Confirme a conta que tem acesso aos registros da família.")
                    Button("Verificar conta iCloud") { Task { await store.familyService?.resume() } }
                }
            } else {
                archive
            }
            AppAccessSettingsSection()
        }
        .navigationTitle("Meus dados")
        .task { await store.familyService?.resume() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await store.familyService?.resume() } }
        }
        .onChange(of: store.canReadSubscriptionArchive) { _, allowed in
            if !allowed { export = nil }
        }
        .alert("Não foi possível exportar", isPresented: Binding(
            get: { problem != nil }, set: { if !$0 { problem = nil } }
        )) { Button("Entendi", role: .cancel) {} } message: { Text(problem ?? "") }
    }

    @ViewBuilder private var archive: some View {
        let original = store.canonicalPortfolio
        let visible = JourneyEngine.scoped(original, scope)
        Section {
            Text("Consulte os registros salvos ou prepare um backup a qualquer momento. Para alterar dados ou usar as outras ferramentas, ative a assinatura.")
                .font(.subheadline).foregroundStyle(Theme.muted)
            Toggle("Ocultar valores", isOn: Binding(get: { store.hideValues }, set: { store.hideValues = $0 }))
            if let family = original.family {
                Picker("Visão dos dados", selection: $scope) {
                    Text(family.name).tag(FamilyScope.family)
                    ForEach(family.people.filter { !$0.inactive }) { person in
                        Text(person.name).tag(FamilyScope.person(person.id))
                    }
                }
            }
        }
        Section("Carteira e histórico") {
            NavigationLink("Patrimônio e investimentos") { SavedHoldingsView(portfolio: visible) }
            NavigationLink("Movimentações e recebimentos") { SavedTransactionsView(portfolio: visible) }
            NavigationLink("Plano cadastrado") { SavedPlanView(portfolio: original) }
            NavigationLink("Importações e patrimônio no tempo") { SavedPortfolioHistoryView(portfolio: visible) }
        }
        Section("Exportação") {
            NavigationLink { FinancialReportView(scope: scope) } label: {
                Label("Exportar relatório em PDF", systemImage: "doc.richtext")
            }.accessibilityIdentifier("archive-export-pdf")

            Button {
                prepareExport { try store.exportBackup() }
            } label: {
                Label(original.family == nil ? "Preparar backup da carteira" : "Preparar backup individual",
                      systemImage: "square.and.arrow.up")
            }.accessibilityIdentifier("subscription-export")
            if original.family != nil {
                Button("Preparar arquivo completo da família") { prepareExport { try store.exportBackup(allFamily: true) } }
            }
            if let file = store.planLocalFile, FileManager.default.fileExists(atPath: file.path) {
                Button("Preparar arquivo de cenários e revisões") {
                    prepareExport {
                        let data = try Data(contentsOf: file)
                        let url = FileManager.default.temporaryDirectory.appendingPathComponent("iNVEST-cenarios-e-revisoes.json")
                        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                        return url
                    }
                }
            }
            if let file = store.retirementLocalFile, FileManager.default.fileExists(atPath: file.path) {
                Button("Preparar configurações locais de renda futura") {
                    prepareExport {
                        let data = try Data(contentsOf: file)
                        let url = FileManager.default.temporaryDirectory.appendingPathComponent("iNVEST-renda-futura.json")
                        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                        return url
                    }
                }
            }
            if let export {
                ShareLink(item: export) { Label("Compartilhar arquivo", systemImage: "square.and.arrow.up") }
                    .accessibilityIdentifier("subscription-share")
            }
        }
    }

    private func prepareExport(_ prepare: () throws -> URL) {
        guard store.canReadSubscriptionArchive else { return }
        do { export = try prepare() }
        catch { problem = "Confira o acesso à carteira e tente novamente." }
    }
}

private struct SavedHoldingsView: View {
    let portfolio: Portfolio

    var body: some View {
        let wealth = portfolio.wealthState
        let knownCash: Decimal? = if portfolio.family == nil {
            portfolio.availableCash
        } else if let balances = portfolio.familyCash, !balances.isEmpty {
            balances.map(\.amount).reduce(0, +)
        } else {
            nil
        }
        List {
            if !portfolio.positions.isEmpty || !wealth.properties.isEmpty || !wealth.liabilities.isEmpty || knownCash != nil {
                Section("Visão geral") {
                    ArchiveAmount(title: "Patrimônio líquido conhecido", amount: portfolio.netWorth + (knownCash ?? 0))
                    ArchiveAmount(title: "Caixa confirmado", amount: knownCash, detail: portfolio.availableCash == nil && knownCash != nil ? "Saldo parcial" : nil)
                }
            }
            Section("Investimentos") {
                if portfolio.positions.isEmpty { Text("Nenhum investimento salvo.").foregroundStyle(.secondary) }
                ForEach(portfolio.positions) { row in
                    NavigationLink {
                        List {
                            Section(row.name) {
                                ArchiveAmount(title: "Valor da posição", amount: row.currentValue)
                                ArchiveAmount(title: "Custo informado", amount: row.costBasis)
                                LabeledContent("Instituição", value: row.institution)
                                LabeledContent("Quantidade", value: row.brokerage?.quantityIsReported == false
                                               ? "A conferir" : FinancialFormat.number(row.quantity, digits: 6))
                                LabeledContent("Origem", value: row.source)
                                LabeledContent("Avaliação", value: row.valuationDate.formatted(date: .numeric, time: .omitted))
                                if let maturity = row.maturity {
                                    LabeledContent("Vencimento", value: maturity.formatted(date: .numeric, time: .omitted))
                                }
                            }
                        }.navigationTitle(row.symbol)
                    } label: {
                        ArchiveAmount(title: row.symbol, amount: row.currentValue, detail: row.institution)
                    }
                }
            }
            if !wealth.properties.isEmpty {
                Section("Imóveis e lotes") {
                    ForEach(wealth.properties) { row in
                        VStack(alignment: .leading, spacing: 6) {
                            ArchiveAmount(title: row.name, amount: row.ownedValue, detail: row.purpose)
                            if row.rentalAmount > 0 {
                                ArchiveAmount(title: "Aluguel mensal da participação", amount: row.rentalAmount * row.ownership / 100)
                            }
                            if let start = row.leaseStart {
                                LabeledContent("Início da locação", value: start.formatted(date: .numeric, time: .omitted))
                            }
                            if let end = row.leaseEnd {
                                LabeledContent("Fim da locação", value: end.formatted(date: .numeric, time: .omitted))
                            }
                        }
                    }
                }
            }
            if !wealth.liabilities.isEmpty {
                Section("Dívidas") {
                    ForEach(wealth.liabilities) {
                        ArchiveAmount(title: $0.name, amount: $0.balance, detail: $0.asOf.formatted(date: .numeric, time: .omitted))
                    }
                }
            }
        }.navigationTitle("Patrimônio")
    }
}

private struct SavedTransactionsView: View {
    let portfolio: Portfolio

    var body: some View {
        List {
            Section("Movimentações B3 e corretoras") {
                if portfolio.movements.isEmpty { Text("Nenhuma movimentação salva.").foregroundStyle(.secondary) }
                ForEach(portfolio.movements.sorted { $0.date > $1.date }) { row in
                    ArchiveAmount(title: row.symbol, amount: row.amount,
                                  detail: "\(row.date.formatted(date: .numeric, time: .omitted)) · \(row.description)")
                }
            }
            if !portfolio.wealthState.entries.isEmpty {
                Section("Recebimentos e despesas cadastrados") {
                    ForEach(portfolio.wealthState.entries.sorted { $0.date > $1.date }) { row in
                        let status = row.received ? (row.isExpense ? "Pago" : "Recebido") : "Previsto"
                        ArchiveAmount(title: row.name, amount: row.isExpense ? -row.amount : row.amount,
                                      detail: "\(status) · \(row.date.formatted(date: .numeric, time: .omitted))")
                    }
                }
            }
            if !portfolio.journeyState.contributions.isEmpty {
                Section("Aportes e retiradas") {
                    ForEach(portfolio.journeyState.contributions.sorted { $0.date > $1.date }) { row in
                        ArchiveAmount(title: row.kind.title, amount: row.amount,
                                      detail: row.date.formatted(date: .numeric, time: .omitted))
                    }
                }
            }
        }.navigationTitle("Movimentações")
    }
}

private struct SavedPlanView: View {
    @Environment(InvestStore.self) private var store
    let portfolio: Portfolio
    @State private var local: PlanLocalState?

    var body: some View {
        List {
            if let plan = portfolio.wealthState.plan {
                Section("Meta") {
                    ArchiveAmount(title: "Renda mensal desejada", amount: plan.monthlyGoal)
                    if let family = portfolio.family {
                        ForEach(family.people.filter { !$0.inactive && $0.participatesInPlan }) { person in
                            ArchiveAmount(title: person.name, amount: person.monthlyContribution,
                                          detail: "Aporte por mês · meta aos \(person.targetAge) anos")
                        }
                    } else {
                        ArchiveAmount(title: "Aporte mensal", amount: plan.monthlyContribution)
                        LabeledContent("Idade da meta", value: "\(plan.targetAge) anos")
                    }
                }
                if !plan.budget.isEmpty || !plan.dependents.isEmpty {
                    Section("Orçamento") {
                        ForEach(plan.budget) { ArchiveAmount(title: $0.name, amount: $0.monthlyCost) }
                        ForEach(plan.dependents) { dependent in
                            ArchiveAmount(title: dependent.name, amount: IncomeBudgetEngine.dependentMonthly(dependent, at: Date()))
                        }
                    }
                }
            } else {
                Section { Text("Nenhuma meta cadastrada.").foregroundStyle(.secondary) }
            }
            if let local, !local.scenarios.isEmpty {
                Section("Rascunhos de cenário") {
                    ForEach(local.scenarios) { scenario in
                        ArchiveAmount(title: scenario.name, amount: scenario.monthlyExtra, detail: "Aporte extra por mês")
                    }
                }
            }
            let household = StrategicPlanEngine.householdKey(portfolio)
            let reviews = local?.reviews.filter { $0.household == household }.sorted { $0.month > $1.month } ?? []
            if !reviews.isEmpty {
                Section("Fechamentos mensais") {
                    ForEach(reviews) { review in
                        VStack(alignment: .leading, spacing: 7) {
                            Text(planMonthTitle(review.month)).font(.subheadline.bold())
                            ArchiveAmount(title: "Patrimônio líquido", amount: review.wealth)
                            ArchiveAmount(title: "Aportes líquidos", amount: review.contributions)
                            ArchiveAmount(title: "Renda passiva líquida", amount: review.income)
                        }
                    }
                }
            }
        }.navigationTitle("Plano cadastrado")
            .task(id: store.planLocalFile) { local = store.planLocalFile.flatMap { try? PlanLocalState.load(from: $0) } }
    }
}

private struct SavedPortfolioHistoryView: View {
    let portfolio: Portfolio

    var body: some View {
        List {
            Section("Importações") {
                if portfolio.imports.isEmpty { Text("Nenhuma importação salva.").foregroundStyle(.secondary) }
                ForEach(portfolio.imports.reversed()) { row in
                    LabeledContent(row.name, value: row.asOf.formatted(date: .numeric, time: .omitted))
                }
            }
            if !portfolio.history.isEmpty {
                Section("Saldos registrados") {
                    ForEach(portfolio.history.sorted { $0.date > $1.date }) { row in
                        ArchiveAmount(title: row.date.formatted(date: .numeric, time: .omitted), amount: row.total, detail: row.source)
                    }
                }
            }
            if !portfolio.orders.isEmpty {
                Section("Ordens salvas") {
                    ForEach(portfolio.orders) { row in
                        ArchiveAmount(title: row.symbol, amount: row.limitPrice, detail: "\(row.kind.title) · \(row.status.title)")
                    }
                }
            }
        }.navigationTitle("Histórico")
    }
}

private struct ArchiveAmount: View {
    @Environment(InvestStore.self) private var store
    let title: String
    let amount: Decimal?
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let amount { PlanAmountRow(title: title, value: amount, hidden: store.hideValues) }
            else { LabeledContent(title, value: "A conferir").font(.subheadline) }
            if let detail { Text(detail).font(.caption).foregroundStyle(Theme.muted) }
        }
    }
}
