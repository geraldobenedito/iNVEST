import SwiftUI
import InvestCore

enum RadarSection: String, CaseIterable {
    case today = "Hoje", allocation = "Alocação", plans = "Operações"
}

struct RadarView: View {
    @Environment(AppRouter.self) private var router
    @Binding var selection: RadarSection
    @Environment(InvestStore.self) private var store
    @State private var showPlan = false
    @State private var showGoals = false
    @State private var showImport = false
    var body: some View {
        let portfolio = store.portfolio
        Screen {
            PageHeading(eyebrow: "Estratégia em acompanhamento", title: "Seu radar.",
                        subtitle: portfolio.lastPositionDate.map { "Carteira de \($0.formatted(date: .numeric, time: .omitted))" } ?? "Comece importando sua carteira")
            Button {router.open(.market)} label:{Label("Mercado e indicadores",systemImage:"globe")}.buttonStyle(ActionSurfaceStyle())
            Picker("Área do Radar", selection: $selection) {
                ForEach(RadarSection.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            if portfolio.positions.isEmpty && selection != .plans {
                Card {
                    Label("Traga sua carteira para o Radar", systemImage: "dot.radiowaves.left.and.right").font(.headline)
                    Text("Com seu extrato, você acompanha concentração, vencimentos e a distância das suas metas.").font(.subheadline).foregroundStyle(Theme.muted)
                    PrimaryButton(title: "Importar minha carteira", icon: "tray.and.arrow.down") { showImport = true }
                }
            } else {
                switch selection {
                case .today: dailyBrief(portfolio)
                case .allocation: allocation(portfolio)
                case .plans: plans(portfolio)
                }
            }
            NavigationLink(value: JourneyRoute.portfolioCoverage) {
                Label("Dados e concentração da carteira", systemImage: "checkmark.shield")
            }.buttonStyle(ActionSurfaceStyle())
            NavigationLink(value: JourneyRoute.incomeCalendar) {
                Label("Próximos pagamentos", systemImage: "calendar")
            }.buttonStyle(ActionSurfaceStyle())
        }.navigationTitle("Radar").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Metas") { showGoals = true } } }
            .sheet(isPresented: $showPlan) { PlanEditor() }
            .sheet(isPresented: $showGoals) { GoalsEditor() }
            .sheet(isPresented: $showImport) { ImportView() }
    }
    private func pendingCount(_ portfolio: Portfolio) -> Int {
        portfolio.orders.count { $0.status == .planned || $0.status == .submitted }
    }
    private func dailyBrief(_ portfolio: Portfolio) -> some View {
        let insights = RadarEngine.insights(portfolio).sorted { $0.priority.rawValue < $1.priority.rawValue }
        let attentionCount = insights.count { $0.priority == .attention }
        let now = Date()
        let propertyFlows = Dictionary(grouping: portfolio.wealthState.entries.filter {
            $0.recurring && $0.date <= now && ($0.endDate.map { $0 >= now } ?? true)
        }, by: \.propertyID)
        return VStack(alignment: .leading, spacing: 22) {
            Card {
                SectionHeading(title:"Direção da sua renda",caption:"Renda passiva e patrimônio futuro")
                if let projection = store.strategicPlan {
                    if let gap = projection.gapAtGoal {
                        PlanAmountRow(title: "Quanto faltaria na data da meta", value: Decimal(gap), hidden: store.hideValues)
                    }
                    if let required = projection.requiredAtGoal {
                        PlanAmountRow(title: "Capital necessário na data", value: Decimal(required), hidden: store.hideValues)
                    }
                    if !projection.issues.isEmpty {
                        Text("Projeção parcial · há dados a conferir").font(.footnote).foregroundStyle(Theme.amber)
                    }
                } else if store.isCalculatingStrategicPlan {
                    ProgressView("Calculando seu plano…")
                } else { Text("Configure e confirme seu plano de renda para acompanhar a meta.") }

                ForEach(portfolio.wealthState.properties) { property in
                    let flows = propertyFlows[property.id] ?? []
                    let net=flows.map{$0.monthlyAmount*($0.isExpense ? -1:1)}.reduce(Decimal.zero,+)
                    if net<0 {Label("\(property.name): custo recorrente líquido de \(FinancialFormat.money(-net)) por mês",systemImage:"exclamationmark.circle").foregroundStyle(Theme.amber).font(.subheadline)}
                }
                Button("Revisar meu plano") {router.tab = .lifePlan}.buttonStyle(ActionSurfaceStyle())
            }
            HStack(spacing: 12) {
                Image(systemName: "dot.radiowaves.left.and.right").font(.title2).foregroundStyle(Theme.cyan)
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(attentionCount) \(attentionCount == 1 ? "ponto" : "pontos") de atenção").font(.headline)
                    Text("Uma leitura da sua carteira, em ordem de prioridade.").font(.caption).foregroundStyle(.white.opacity(0.85))
                }
                Spacer(minLength: 0)
            }.padding(20).foregroundStyle(.white).background(Theme.hero, in: RoundedRectangle(cornerRadius: 23))
            Card {
                ForEach(insights) { insight in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: insight.icon).font(.subheadline.weight(.semibold))
                            .foregroundStyle(insight.priority == .attention ? Theme.amber : Theme.blue)
                            .frame(width: 34, height: 34).background(insight.priority == .attention ? Theme.amber.opacity(0.08) : Theme.ice, in: RoundedRectangle(cornerRadius: 11))
                        VStack(alignment: .leading, spacing: 5) {
                            Text(insight.title).font(.subheadline.weight(.semibold))
                            Text(insight.detail).font(.caption).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                        }
                    }.padding(.vertical, 5)
                    if insight.id != insights.last?.id { Divider() }
                }
            }
            Button { selection = .plans } label: {
                HStack {
                    Label("Meus planos", systemImage: "checklist").font(.subheadline.weight(.semibold))
                    Spacer(); Text("\(pendingCount(portfolio)) em aberto").font(.caption); Image(systemName: "chevron.right").font(.caption2)
                }.padding(20).foregroundStyle(Theme.blue).background(.white, in: RoundedRectangle(cornerRadius: 20))
            }.buttonStyle(.plain).accessibilityIdentifier("radar-open-plans")
            Text("Sinais calculados com seus dados. Revise a referência e confirme a execução na corretora.").font(.caption).foregroundStyle(Theme.muted)
        }
    }
    private func plans(_ portfolio: Portfolio) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            SectionHeading(title: "Do plano à confirmação", caption: "\(pendingCount(portfolio)) em aberto · acompanhe cada etapa")
            PrimaryButton(title: "Planejar operação", icon: "plus") { showPlan = true }
            if portfolio.orders.isEmpty {
                Card {
                    Label("Tudo começa com um plano", systemImage: "checklist").font(.headline)
                    Text("Registre uma intenção e acompanhe o status depois de conferir a execução na corretora.").font(.subheadline).foregroundStyle(Theme.muted)
                }
            }
            ForEach(portfolio.orders) { order in orderCard(order) }
        }.accessibilityIdentifier("radar-plans-section")
    }
    private func allocation(_ portfolio: Portfolio) -> some View {
        Card {
            SectionHeading(title: "Atual versus desejado", caption: "Metas pessoais · valores em reais e pontos percentuais")
            ForEach(RadarEngine.allocation(portfolio).filter { $0.value > 0 || $0.targetPercent > 0 }) { row in
                VStack(alignment: .leading, spacing: 8) {
                    HStack { Label(row.assetClass.title, systemImage: row.assetClass.icon).font(.subheadline.bold()); Spacer(); Text("\(FinancialFormat.number(row.currentPercent))% / \(FinancialFormat.number(row.targetPercent))%").font(.caption.monospacedDigit()) }
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.background)
                            Capsule().fill(Theme.color(row.assetClass)).frame(width: proxy.size.width * min(1, FinancialFormat.double(row.currentPercent) / 100))
                            Rectangle().fill(Theme.ink).frame(width: 2, height: 14).offset(x: max(0, proxy.size.width * FinancialFormat.double(row.targetPercent) / 100 - 1))
                        }
                    }.frame(height: 9)
                    Text("Diferença: \(row.adjustment >= 0 ? "+" : "−")\(FinancialFormat.money(abs(row.adjustment)))").font(.caption).foregroundStyle(Theme.muted).moneyPrivacy(store.hideValues)
                }.padding(.vertical, 6)
            }
            Text("A diferença supõe patrimônio constante. Ela não é caixa disponível nem uma recomendação de compra ou venda.").font(.caption).foregroundStyle(Theme.muted)
        }
    }
    private func orderCard(_ order: PlannedOrder) -> some View {
        Card {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text(order.symbol).font(.headline)
                    Text("\(order.kind.title) · \(FinancialFormat.number(order.quantity, digits: 6)) unidades").font(.subheadline).foregroundStyle(Theme.muted)
                }
                Spacer(); Tag(text: order.status.title)
            }
            if let price = order.limitPrice { Text("Preço limite planejado: \(FinancialFormat.money(price))").font(.caption) }
            if !order.note.isEmpty { Text(order.note).font(.subheadline).foregroundStyle(Theme.muted) }
            Picker("Status", selection: Binding(get: { order.status }, set: { status in
                store.update { p in if let index = p.orders.firstIndex(where: { $0.id == order.id }) { p.orders[index].status = status } }
            })) { ForEach(PlanStatus.allCases) { Text($0.title).tag($0) } }.pickerStyle(.menu)
            Text("Confirme após verificar execução e liquidação no extrato. A mudança de status não cria movimentações nem envia ordens.").font(.caption).foregroundStyle(Theme.muted)
        }
    }
}

struct PlanEditor: View {
    @Environment(InvestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var ownerID=""
    @State private var symbol = ""
    @State private var kind: MovementKind = .buy
    @State private var quantity = ""
    @State private var price = ""
    @State private var note = ""
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                FamilyNewOwnerPicker(ownerID:$ownerID)
                Section("Operação planejada") {
                    TextField("Ativo", text: $symbol).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    Picker("Intenção", selection: $kind) { Text("Compra").tag(MovementKind.buy); Text("Venda").tag(MovementKind.sell) }
                    TextField("Quantidade", text: $quantity).keyboardType(.decimalPad)
                    MoneyField("Preço limite (opcional)",text:$price)
                    TextField("Motivo e pontos de atenção", text: $note, axis: .vertical).lineLimit(3...6)
                }
                Section { Text("Este é um registro de acompanhamento. O iNVEST não envia ordens à corretora. Não inclua no caixa valores que ainda não foram liquidados.").font(.subheadline).foregroundStyle(Theme.muted) }
                if let error { Text(error).foregroundStyle(.red) }
            }.navigationTitle("Planejar operação").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Salvar") {
                        if store.canonicalPortfolio.family != nil,ownerID.isEmpty {error="Escolha o titular desta operação.";return}
                        guard !symbol.trimmingCharacters(in: .whitespaces).isEmpty, let q = FinancialFormat.parse(quantity), q > 0,
                              price.isEmpty || (FinancialFormat.parse(price).map { $0 > 0 } ?? false) else { error = "Informe ativo, quantidade positiva e preço válido."; return }
                        let code = symbol.trimmingCharacters(in: .whitespaces).uppercased()
                        let owned=ownerID.isEmpty ? store.portfolio:FamilyLedger.projection(store.canonicalPortfolio,personID:ownerID)
                        guard !owned.orders.contains(where: { $0.symbol == code && $0.kind == kind && ($0.status == .planned || $0.status == .submitted) }) else {
                            error = "Já existe um plano pendente para este ativo e direção. Confira sua execução antes de duplicar."; return
                        }
                        if store.update(ownerID:ownerID.isEmpty ? nil:ownerID,{ $0.orders.append(.init(symbol: code, kind: kind, quantity: q, limitPrice: FinancialFormat.parse(price), note: note)) }) { dismiss() }
                    } }
                }
        }
    }
}

struct GoalsEditor: View {
    @Environment(InvestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var targets: [AssetClass: String] = [:]
    @State private var cash = ""
    @State private var cashOwner=""
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(AssetClass.allCases) { kind in
                        HStack { Text(kind.title); Spacer(); TextField("0", text: Binding(get: { targets[kind] ?? "0" }, set: { targets[kind] = $0 })).multilineTextAlignment(.trailing).keyboardType(.decimalPad).frame(width: 80); Text("%") }
                    }
                    Button("Distribuir 25% em cada pilar") {
                        for kind in AssetClass.allCases { targets[kind] = kind == .other ? "0" : "25" }
                    }
                } header: { Text("Metas de alocação") } footer: { Text("Personalize os quatro pilares da sua estratégia. Os percentuais precisam somar 100%.") }
                Section {
                    if let family=store.canonicalPortfolio.family {
                        Picker("Titular do caixa",selection:$cashOwner) {
                            Text("Escolha uma pessoa").tag("")
                            ForEach(family.people.filter{!$0.inactive}) {Text($0.name).tag($0.id)}
                        }
                        Text("O saldo é individual. A visão Família só soma o caixa quando todos os integrantes ativos confirmam um valor, inclusive zero.").font(.caption)
                    }
                    MoneyField("Saldo livre confirmado (opcional)",text:$cash)
                } header: { Text("Caixa nas instituições") } footer: { Text("Informe apenas recursos livres, sem somar aplicações ou valores a liquidar. Esse caixa é acompanhado separadamente do patrimônio dos extratos.") }
                if let error { Text(error).foregroundStyle(.red) }
            }.navigationTitle("Sua estratégia").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Salvar") { save() } }
                }
                .onAppear {
                    for kind in AssetClass.allCases { targets[kind] = FinancialFormat.editable(store.portfolio.targets.first { $0.assetClass == kind }?.percent ?? 0) }
                    cashOwner=store.editingPersonID ?? ""
                    loadCash()
                }.onChange(of:cashOwner) {_,_ in loadCash()}
        }
    }
    private func loadCash() {
        let balance=store.canonicalPortfolio.family == nil ? store.portfolio.availableCash:store.canonicalPortfolio.familyCash?.first{$0.personID==cashOwner}?.amount
        cash=balance.map(FinancialFormat.editable) ?? ""
    }
    private func save() {
        let parsed = AssetClass.allCases.compactMap { kind -> AllocationTarget? in
            guard let percent = FinancialFormat.parse(targets[kind] ?? "0"), (0...100).contains(percent) else { return nil }
            return .init(kind, percent)
        }
        guard parsed.count == AssetClass.allCases.count, parsed.map(\.percent).reduce(0, +) == 100,
              cash.isEmpty || (FinancialFormat.parse(cash).map { $0 >= 0 } ?? false) else {
            error = "As metas devem somar 100%. Confira também o caixa informado."; return
        }
        if store.canonicalPortfolio.family != nil,cashOwner.isEmpty {error="Escolha o titular do caixa.";return}
        if store.update({ p in
            p.targets=parsed
            if p.family != nil {
                var balances=p.familyCash ?? [];balances.removeAll{$0.personID==cashOwner}
                if let value=FinancialFormat.parse(cash) {balances.append(.init(personID:cashOwner,amount:value,confirmedAt:Date()))}
                p.familyCash=balances
            }else{p.availableCash=FinancialFormat.parse(cash);p.cashConfirmedAt=cash.isEmpty ? nil:Date()}
        }) {dismiss()}
    }
}
