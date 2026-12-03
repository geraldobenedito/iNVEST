import SwiftUI
import InvestCore

private enum PositionSort: String, CaseIterable {
    case value = "Maior valor", name = "Nome", institution = "Instituição"
}

struct PortfolioView: View {
    @Environment(InvestStore.self) private var store
    @State private var query = ""
    @State private var assetClass: AssetClass?
    @State private var showNew = false
    @State private var showImport = false
    @State private var sort: PositionSort = .value
    @ScaledMetric(relativeTo: .body) private var classCardWidth = 142.0
    private func filteredPositions(_ positions: [Position]) -> [Position] {
        positions.filter {
            (assetClass == nil || $0.assetClass == assetClass) &&
            (query.isEmpty || ($0.symbol + $0.name + $0.institution).localizedCaseInsensitiveContains(query))
        }.sorted {
            switch sort {
            case .value: ($0.currentValue ?? 0) > ($1.currentValue ?? 0)
            case .name: $0.symbol.localizedStandardCompare($1.symbol) == .orderedAscending
            case .institution: ($0.institution + $0.symbol).localizedStandardCompare($1.institution + $1.symbol) == .orderedAscending
            }
        }
    }
    var body: some View {
        let portfolio = store.portfolio
        let filtered = filteredPositions(portfolio.positions)
        let byClass = Dictionary(grouping: portfolio.positions, by: \.assetClass)
        Screen {
            PageHeading(eyebrow: "Seus investimentos", title: "Minha carteira.", subtitle: "Explore por classe, ativo ou instituição.")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    classCard(nil, positions: portfolio.positions)
                    ForEach(AssetClass.allCases.filter { byClass[$0] != nil }) { kind in
                        classCard(kind, positions: byClass[kind] ?? [])
                    }
                }
            }
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(filtered.count) \(filtered.count == 1 ? "investimento" : "investimentos")").font(.headline)
                    if assetClass != nil || !query.isEmpty {
                    Text(filtered.contains { $0.currentValue == nil } ? "Total parcial da seleção" : "Total da seleção").font(.caption2).foregroundStyle(Theme.muted)
                    Text(!filtered.isEmpty && filtered.allSatisfy { $0.currentValue == nil } ? "Sem avaliação" : FinancialFormat.money(filtered.compactMap(\.currentValue).reduce(0, +)))
                        .font(.title3.weight(.semibold)).moneyPrivacy(store.hideValues)
                    } else if let date = portfolio.lastPositionDate {
                        Text("Base de \(date.formatted(date: .numeric, time: .omitted))").font(.caption2).foregroundStyle(Theme.muted)
                    }
                }
                Spacer()
                Menu {
                    Picker("Ordenar por", selection: $sort) { ForEach(PositionSort.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                } label: {
                    Label(sort.rawValue, systemImage: "arrow.up.arrow.down").font(.caption.weight(.semibold)).padding(12).background(.white, in: Capsule())
                }.accessibilityIdentifier("portfolio-sort").accessibilityValue(sort.rawValue)
            }
            if filtered.isEmpty {
                if portfolio.positions.isEmpty {
                    Card {
                        Label("Sua carteira começa com um extrato", systemImage: "tray.and.arrow.down").font(.headline)
                        Text("Traga a posição da B3, XP ou UBS para reunir seus investimentos aqui.").font(.subheadline).foregroundStyle(Theme.muted)
                        PrimaryButton(title: "Importar investimentos", icon: "tray.and.arrow.down") { showImport = true }
                        Button("Adicionar investimento manualmente") { showNew = true }.font(.subheadline).frame(maxWidth: .infinity, minHeight: 44)
                    }
                } else {
                    ContentUnavailableView.search(text: query.isEmpty ? "Nenhum investimento nesta classe" : query)
                    Button("Mostrar todos os investimentos") { query = ""; assetClass = nil }.frame(minHeight: 44)
                }
            } else {
                Card {
                    ForEach(filtered) { position in
                        NavigationLink { PositionDetail(positionID: position.id) } label: {
                            HStack(spacing: 8) { PositionRow(position: position, hideValues: store.hideValues); Image(systemName: "chevron.right").font(.caption2).foregroundStyle(Theme.muted) }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        if position.id != filtered.last?.id { Divider() }
                    }
                }
                Text("Importações de posição não informam necessariamente o custo de compra. O app só exibe resultado quando essa base está disponível.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
        }.navigationTitle("Carteira").navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Ativo ou instituição")
            .toolbar { ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showImport = true } label: { Image(systemName: "tray.and.arrow.down") }.accessibilityLabel("Importar investimentos")
                Button { showNew = true } label: { Image(systemName: "plus") }.accessibilityLabel("Novo investimento")
            } }
            .sheet(isPresented: $showNew) { PositionEditor() }
            .sheet(isPresented: $showImport) { ImportView() }
    }
    private func classCard(_ kind: AssetClass?, positions: [Position]) -> some View {
        let selected = assetClass == kind
        let values = positions.compactMap(\.currentValue)
        return Button { assetClass = kind } label: {
            VStack(alignment: .leading, spacing: 10) {
                Label(kind?.title ?? "Todos", systemImage: kind?.icon ?? "square.grid.2x2").font(.caption.weight(.medium))
                Text(values.isEmpty && !positions.isEmpty ? "Sem avaliação" : FinancialFormat.money(values.reduce(0, +)))
                    .font(.subheadline.weight(.semibold)).moneyPrivacy(store.hideValues)
                Text("\(positions.count) \(positions.count == 1 ? "posição" : "posições")\(positions.contains { $0.currentValue == nil } ? " · parcial" : "")")
                    .font(.caption2).foregroundStyle(selected ? .white.opacity(0.8) : Theme.muted)
            }.frame(width: classCardWidth, alignment: .leading).padding(16)
                .foregroundStyle(selected ? .white : Theme.ink)
                .background(selected ? Theme.midnight : .white, in: RoundedRectangle(cornerRadius: 20))
                .overlay(alignment: .topTrailing) { if selected { Image(systemName: "checkmark.circle.fill").font(.caption).foregroundStyle(Theme.cyan).padding(12) } }
        }.buttonStyle(.plain).accessibilityIdentifier("portfolio-filter-\(kind?.rawValue ?? "all")")
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct PositionDetail: View {
    @Environment(InvestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var positionID: String
    var showOriginalPosition = false
    @State private var editing: Position?
    @State private var confirmDelete = false
    @State private var quoteStatus: String?
    private var position: Position? {
        let positions = showOriginalPosition ? store.canonicalPortfolio.positions : store.portfolio.positions
        return positions.first { $0.id == positionID }
    }
    var body: some View {
        Screen {
            if let position {
                PageHeading(eyebrow: position.assetClass.title, title: position.symbol, subtitle: position.name)
                if showOriginalPosition, store.planningPortfolio.family != nil {
                    Text("Posição original cadastrada · antes da divisão patrimonial.")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
                Card {
                    Text(position.currentValue.map(FinancialFormat.money) ?? "Sem avaliação").font(.largeTitle.weight(.medium)).moneyPrivacy(store.hideValues)
                    detail("Quantidade",position.brokerage?.quantityIsReported == false ? "Não informada no extrato":FinancialFormat.number(position.quantity,digits:6))
                    if let lent = position.loanedQuantity, lent > 0 { detail("Em empréstimo como doador", FinancialFormat.number(lent, digits: 6)) }
                    detail("Valor unitário implícito", position.unitPrice.map(FinancialFormat.money) ?? "Não informado")
                    detail("Custo total informado", position.costBasis.map(FinancialFormat.money) ?? "Não informado")
                    if let gain = position.gain { detail("Resultado não realizado", FinancialFormat.money(gain)) }
                    Divider()
                    detail("Instituição", position.institution)
                    detail("Emissor", position.issuer.isEmpty ? "Não informado" : position.issuer)
                    detail("Data-base", position.asOf.formatted(date: .numeric, time: .omitted))
                    detail("Origem", position.source)
                    if let quote = position.appliedQuote {
                        detail("Cotação aplicada · brapi", quote.date.formatted(date: .numeric, time: .shortened))
                        detail("Preço por unidade", FinancialFormat.money(quote.unitPrice))
                        detail("Valor na base original", position.marketValue.map(FinancialFormat.money) ?? "Sem avaliação")
                    }
                    if let maturity = position.maturity { detail("Vencimento", maturity.formatted(date: .numeric, time: .omitted)) }
                }
                if let brokerage=position.brokerage,!brokerage.lots.isEmpty {
                    Card {
                        SectionHeading(title:"Lotes originais do extrato",caption:"\(brokerage.market):\(position.symbol) · antes da divisão patrimonial, sem conversão cambial")
                        ForEach(Array(brokerage.lots.enumerated()),id:\.offset) {_,lot in
                            VStack(alignment:.leading,spacing:4) {
                                Text("\(lot.date.formatted(date:.numeric,time:.omitted)) · \(FinancialFormat.number(lot.quantity,digits:6)) ações").font(.subheadline.bold())
                                Text(lot.origin).font(.caption)
                                if let cost=lot.reportedCost {
                                    Text("Cost / Other Basis: \(FinancialFormat.number(cost,digits:6)) \(lot.costCurrency ?? "moeda não informada")").font(.caption)
                                }
                            }
                        }
                        Text("O campo original da UBS é preservado para conferência. Não representa custo médio fiscal em reais.").font(.caption).foregroundStyle(Theme.muted)
                    }
                }
                Card {
                    SectionHeading(title: "Como este ativo paga", caption: nil)
                    Text(PaymentPattern.detect(position).title)
                    Text("Exposição · " + InvestmentExposure.classify(position).title)
                    Text("Moeda do extrato · " + (position.brokerage?.valueCurrency ?? "BRL"))
                    Text("Mercado ou custódia · " + (position.brokerage?.market ?? position.institution))
                    let pattern = PaymentPattern.detect(position)
                    if pattern.installments != nil || pattern == .coupon || pattern == .maturity {
                        NavigationLink { PositionPaymentEditor(position: position) } label: {
                            Label("Programar fluxo deste ativo", systemImage: "calendar").frame(minHeight: 44)
                        }
                    }
                }
                NavigationLink { CostReviewView(symbol:position.symbol,initialOwnerID:store.canonicalPortfolio.family?.assignments["position:"+position.id]?.first?.personID) } label: { Label("Preço médio e conciliação",systemImage:"checkmark.shield").frame(minHeight:44) }
                Text("O valor unitário implícito é o total dividido pela quantidade. Ele não é preço médio fiscal nem uma cotação em tempo real.")
                    .font(.caption).foregroundStyle(Theme.muted)
                if position.isListed && (position.assetClass == .brazilStocks || position.assetClass == .realEstate) {
                    NavigationLink { FundamentalsView(initialSymbol: position.symbol, initialRealEstate: position.assetClass == .realEstate) } label: {
                        Label("Explorar indicadores do ativo", systemImage: "viewfinder").font(.subheadline.bold()).frame(maxWidth: .infinity).padding(16).background(Theme.ice.opacity(0.4), in: RoundedRectangle(cornerRadius: 18))
                    }
                }
                if let quote = store.marketQuotes.first(where: { $0.symbol == position.symbol }) {
                    Card {
                        SectionHeading(title: "Última cotação consultada", caption: "brapi · \(quote.timestamp.formatted(date: .numeric, time: .shortened))")
                        Text(FinancialFormat.money(quote.price)).font(.title)
                        Text("A consulta de Mercado é separada da cotação aplicada ao patrimônio.").font(.caption).foregroundStyle(Theme.muted)
                    }
                }
                if position.supportsMarketValuation, !showOriginalPosition {
                    Button {
                        Task { quoteStatus = await store.revaluePositions(positionID: position.id) }
                    } label: {
                        Label(store.isRefreshing ? "Consultando…" : "Atualizar valor pela cotação", systemImage: "arrow.clockwise")
                    }.buttonStyle(ActionSurfaceStyle()).disabled(store.isRefreshing)
                    if let quoteStatus { Text(quoteStatus).font(.caption).foregroundStyle(Theme.muted) }
                }
                if !showOriginalPosition {
                    PrimaryButton(title: "Editar investimento", icon: "square.and.pencil") { editing = position }
                    Button("Excluir posição", role: .destructive) { confirmDelete = true }.frame(maxWidth: .infinity)
                }
            }
        }.navigationTitle("Investimento").navigationBarTitleDisplayMode(.inline)
            .sheet(item: $editing) { PositionEditor(existing: $0) }
            .confirmationDialog("Excluir esta posição da carteira?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Excluir posição", role: .destructive) {
                    if store.update({ $0.positions.removeAll { $0.id == positionID } }) { dismiss() }
                }
            } message: { Text("O histórico de movimentações será preservado.") }
    }
    private func detail(_ key: String, _ value: String) -> some View {
        HStack(alignment: .top) { Text(key).foregroundStyle(Theme.muted); Spacer(); Text(value).multilineTextAlignment(.trailing) }.font(.subheadline)
    }
}

struct PositionEditor: View {
    @Environment(InvestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var existing: Position?
    @State private var ownerID=""
    @State private var jointlyOwned=false
    @State private var shares:[String:Decimal]=[:]
    @State private var symbol = ""
    @State private var name = ""
    @State private var institution = ""
    @State private var issuer = ""
    @State private var kind: AssetClass = .brazilStocks
    @State private var quantity = ""
    @State private var value = ""
    @State private var cost = ""
    @State private var asOf = Date()
    @State private var hasMaturity = false
    @State private var maturity = Date()
    @State private var error: String?
    private var editingShare:Bool {
        guard let existing,case .person=store.familyScope else{return false}
        return (store.canonicalPortfolio.family?.assignments["position:"+existing.id]?.count ?? 0)>1
    }
    var body: some View {
        NavigationStack {
            Form {
                if let existing {
                    FamilyEditNotice(key:"position:"+existing.id)
                    if store.canonicalPortfolio.family != nil,let record=try? FamilyEntity(.position,existing.id,existing) {NavigationLink("Revisar titularidade deste bem") {FamilyOwnershipEditor(record:record)}}
                } else if let family=store.canonicalPortfolio.family {
                    Section("Patrimônio individual ou conjunto?") {
                        Toggle("Bem adquirido em conjunto",isOn:$jointlyOwned)
                        if jointlyOwned {
                            ForEach(family.people.filter{!$0.inactive}) {person in TextField("\(person.name) (%)",value:Binding(get:{shares[person.id] ?? 0},set:{shares[person.id]=$0}),format:.number).keyboardType(.decimalPad)}
                            Text("As participações devem somar 100%. O total familiar conta este investimento uma única vez. A renda e o histórico mantêm os titulares dos seus registros.").font(.caption)
                        } else {Picker("Titular",selection:$ownerID) {Text("Selecione").tag("");ForEach(family.people.filter{!$0.inactive}) {Text($0.name).tag($0.id)}}}
                    }
                }
                Section("Identificação") {
                    TextField("Código ou nome do investimento", text: $symbol).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    TextField("Descrição", text: $name)
                    Picker("Classe", selection: $kind) { ForEach(AssetClass.allCases) { Text($0.title).tag($0) } }
                    TextField("Instituição ou corretora", text: $institution)
                    TextField("Emissor", text: $issuer)
                }
                Section {
                    TextField("Quantidade (se informada)", text: $quantity).keyboardType(.decimalPad)
                    MoneyField(editingShare ? "Valor da sua participação (opcional)":"Valor total atualizado (opcional)",text:$value)
                    MoneyField(editingShare ? "Custo da sua participação (opcional)":"Custo total de aquisição (opcional)",text:$cost)
                    if editingShare {Text("Você está editando sua parcela deste bem conjunto. Para informar o valor integral, use a visão Família.").font(.caption)}
                    DatePicker("Data-base", selection: $asOf, in: ...Date(), displayedComponents: .date)
                } header: { Text("Posição") } footer: { Text("Informe valores totais da posição, em reais. Deixe a avaliação vazia se desconhecida. Inclua as taxas no custo de aquisição.") }
                Section {
                    Toggle("Tem vencimento", isOn: $hasMaturity)
                    if hasMaturity { DatePicker("Vencimento", selection: $maturity, displayedComponents: .date) }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }.navigationTitle(existing == nil ? "Novo investimento" : "Editar investimento").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Salvar") { save() }.fontWeight(.semibold) }
                }
                .onAppear {
                    guard let p = existing else { return }
                    symbol = p.symbol; name = p.name; institution = p.institution; issuer = p.issuer; kind = p.assetClass
                    quantity = p.brokerage?.quantityIsReported == false ? "":FinancialFormat.editable(p.quantity)
                    value = p.marketValue.map(FinancialFormat.editable) ?? ""
                    cost = p.costBasis.map(FinancialFormat.editable) ?? ""
                    asOf = p.asOf > .distantPast ? p.asOf : Date()
                    hasMaturity = p.maturity != nil; maturity = p.maturity ?? Date()
                }
        }
    }
    private func save() {
        if store.canonicalPortfolio.family != nil,existing==nil {
            if jointlyOwned {
                let allocation=shares.filter{$0.value>0}
                guard allocation.count>=2,allocation.values.reduce(0,+)==100,allocation.values.allSatisfy({$0<=100}) else{error="Informe participações de pelo menos duas pessoas que somem 100%.";return}
            } else if ownerID.isEmpty {error="Escolha o titular deste investimento.";return}
        }
        let preservesUnknownQuantity=quantity.isEmpty && existing?.brokerage?.quantityIsReported == false
        guard !symbol.trimmingCharacters(in: .whitespaces).isEmpty, let q = preservesUnknownQuantity ? Decimal(1):FinancialFormat.parse(quantity), q > 0,
              value.isEmpty || (FinancialFormat.parse(value).map { $0 >= 0 } ?? false),
              cost.isEmpty || (FinancialFormat.parse(cost).map { $0 >= 0 } ?? false) else {
            error = "Informe um código, quantidade positiva e valores válidos."; return
        }
        var position = Position(id: existing?.id ?? UUID().uuidString, symbol: symbol.trimmingCharacters(in: .whitespaces).uppercased(),
                                name: name.isEmpty ? symbol : name, institution: institution.isEmpty ? "Manual" : institution,
                                issuer: issuer, assetClass: kind, quantity: q, marketValue: FinancialFormat.parse(value),
                                costBasis: FinancialFormat.parse(cost), asOf: asOf, maturity: hasMaturity ? maturity : nil,
                                source: "Cadastro manual", importIdentity: existing?.importIdentity, loanedQuantity: existing?.loanedQuantity)
        position.brokerage=existing?.brokerage
        if !preservesUnknownQuantity {position.brokerage?.quantityIsReported=true}
        if let existing, existing.symbol == position.symbol, existing.quantity == position.quantity,
           existing.marketValue == position.marketValue,
           Calendar.current.isDate(existing.asOf, inSameDayAs: position.asOf), position.supportsMarketValuation {
            position.appliedQuote = existing.appliedQuote
        }
        if jointlyOwned,existing==nil {
            if store.update({p in p.positions.append(position);p.family?.assignments["position:"+position.id]=shares.filter{$0.value>0}.map{FamilyShare($0.key,$0.value)}}) {dismiss()}
        } else if store.upsert(position,ownerID:existing==nil && !ownerID.isEmpty ? ownerID:nil) { dismiss() }
    }
}
