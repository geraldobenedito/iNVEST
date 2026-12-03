import SwiftUI
import InvestCore

struct AssetPurposeView:View {
    @Environment(InvestStore.self) private var store
    @Environment(AppRouter.self) private var router
    @State private var showCash=false
    var body:some View {
        List {
            Section {Text("Classifique cada ativo pelo uso pretendido. A ausência de provento no extrato não prova que ele não distribui renda. Percentuais usam ativos brutos avaliados; dívidas ficam separadas.").font(.caption)}
            Section("Complete sua base") {
                Button("Confirmar caixa por titular") {showCash=true}.frame(minHeight:44)
                Button("Revisar avaliações no patrimônio") {router.paths[.portfolio]=[];router.tab = .portfolio}.frame(minHeight:44)
            }
            ForEach(store.journey?.wealth.assets ?? []) {asset in
                NavigationLink {AssetPurposeEditor(asset:asset)} label:{VStack(alignment:.leading,spacing:5) {Text(asset.name).font(.headline);Text(asset.purpose.title+(asset.isSuggested ? " · sugestão":"")).font(.subheadline);Text(asset.value.map(FinancialFormat.money) ?? "Sem avaliação").font(.caption).moneyPrivacy(store.hideValues);if let date=asset.asOf {Text("Base de \(date.formatted(date:.numeric,time:.omitted))").font(.caption2).foregroundStyle(.secondary)}}}
            }
        }.navigationTitle("Finalidades dos ativos").sheet(isPresented:$showCash) {GoalsEditor()}
    }
}
struct AssetPurposeEditor:View {
    @Environment(InvestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let asset:JourneyAsset
    @State private var purpose:AssetPurpose = .unknown
    @State private var participates=true
    var body:some View {
        Form {
            Section(asset.name) {
                Picker("Finalidade",selection:$purpose) {ForEach(AssetPurpose.allCases,id:\.self) {Text($0.title).tag($0)}}
                Toggle("Participa do plano de renda",isOn:$participates)
                Text(asset.isFinancial ? "O capital financeiro marcado entra na projeção. Caixa precisa estar confirmado e pode ser reservado fora do plano.":"O imóvel continua no patrimônio. Participar do plano inclui somente sua renda recorrente cadastrada; o valor do imóvel não é convertido em capital disponível.").font(.caption)
                Button("Salvar finalidade") {if store.update({p in p.journeyState.assets.removeAll{$0.id==asset.id};p.journeyState.assets.append(.init(id:asset.id,purpose:purpose,participatesInPlan:participates))}) {dismiss()}}
            }
        }.navigationTitle("Papel no patrimônio").onAppear {purpose=asset.purpose;participates=asset.participatesInPlan}
    }
}
struct ContributionView:View {
    @Environment(InvestStore.self) private var store
    @State private var owner=""
    @State private var date=Date()
    @State private var amount:Decimal=0
    @State private var kind:CapitalFlowKind = .deposit
    @State private var note=""
    @State private var reference: Movement?
    @State private var showReferences = false
    @State private var confirmed=false
    private var flows:[CapitalFlow] {store.canonicalPortfolio.journeyState.contributions.sorted{$0.date>$1.date}}
    private var canChooseReference: Bool {
        store.canonicalPortfolio.family?.people.contains { $0.id == owner && !$0.inactive } ?? true
    }

    private var currentReference: Movement? {
        guard let reference else { return nil }
        let portfolio = store.canonicalPortfolio
        guard portfolio.family == nil || JourneyEngine.owners(portfolio, key: "movement:" + reference.id).contains(owner) else { return nil }
        return portfolio.movements.first { $0.id == reference.id && $0.isContributionReference }
    }

    var body:some View {
        let current = currentReference
        let referenceIsAvailable = reference == nil || current != nil
        Form {
            Section("Dinheiro novo para o plano") {
                Text("Compras, vendas, reinvestimentos e transferências de custódia não são aportes. Confirme somente a entrada ou retirada de capital. Transferências entre integrantes não contam como aporte familiar. Este registro acompanha o compromisso; não altera o caixa nem duplica seu patrimônio.").font(.caption)
                if let f=store.canonicalPortfolio.family {Picker("Titular",selection:$owner) {Text("Selecione").tag("");ForEach(f.people.filter{!$0.inactive}) {Text($0.name).tag($0.id)}}}
                Picker("Tipo",selection:$kind) {ForEach(CapitalFlowKind.allCases,id:\.self) {Text($0.title).tag($0)}}
                DatePicker("Data",selection:$date,in:...Date(),displayedComponents:.date)
                MoneyField("Valor confirmado",value:$amount)
                TextField("Observação",text:$note)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Referência opcional do extrato")
                    if let reference = current ?? reference {
                        ContributionReferenceRow(movement: reference, hideValues: store.hideValues)
                    }
                    Button {
                        showReferences = true
                    } label: {
                        Label(reference == nil ? "Buscar no extrato" : "Alterar referência", systemImage: "magnifyingglass")
                    }
                    .buttonStyle(ActionSurfaceStyle())
                    .accessibilityIdentifier("contribution-open-reference")
                    .disabled(!canChooseReference)
                    if !canChooseReference {
                        Text("Selecione o titular para consultar o extrato.").font(.caption).foregroundStyle(.secondary)
                    } else if !referenceIsAvailable {
                        Text("Esta referência ficou indisponível. Escolha outro lançamento ou continue sem referência.")
                            .font(.caption).foregroundStyle(Theme.amber)
                    }
                }
                Toggle("Conferi a origem e confirmei o valor",isOn:$confirmed)
                Button("Registrar movimento de capital") {
                    guard reference == nil || currentReference != nil else { return }
                    if store.update(ownerID: owner.isEmpty ? nil : owner, { p in
                        p.journeyState.contributions.append(.init(ownerID: p.family == nil ? nil : owner, date: date, amount: amount,
                                                                  kind: kind, sourceMovementID: reference?.id, note: note))
                    }) { amount=0;note="";reference=nil;confirmed=false }
                }.disabled(!confirmed || amount<=0 || !canChooseReference || !referenceIsAvailable)
            }
            Section("Movimentos confirmados · plano familiar ou individual") {
                ForEach(flows) {flow in
                    VStack(alignment:.leading,spacing:6) {Text(flow.kind.title).font(.headline);Text("\(flow.date.formatted(date:.numeric,time:.omitted)) · \(FinancialFormat.money(flow.amount))").moneyPrivacy(store.hideValues);if let id=flow.ownerID {Text(store.canonicalPortfolio.family?.people.first{$0.id==id}?.name ?? "Titular").font(.caption)};if !flow.note.isEmpty {Text(flow.note).font(.caption)};if let source=flow.sourceMovementID,!store.canonicalPortfolio.movements.contains(where:{$0.id==source}) {Text("Referência do extrato removida. O registro confirmado permanece; revise ou remova se necessário.").font(.caption).foregroundStyle(Theme.amber)};Button("Remover registro",role:.destructive) {_ = store.update(ownerID:flow.ownerID){$0.journeyState.contributions.removeAll{$0.id==flow.id}}}.frame(minHeight:44)}
                }
                if flows.isEmpty {Text("Nenhum aporte ou retirada confirmado.")}
            }
        }
        .navigationTitle("Aportes e retiradas")
        .task { if owner.isEmpty { owner = store.editingPersonID ?? "" } }
        .onChange(of: owner) { _, _ in reference = nil; confirmed = false }
        .onChange(of: reference?.id) { _, _ in confirmed = false }
        .sheet(isPresented: $showReferences) {
            ContributionReferenceView(ownerID: owner, selection: $reference)
        }
    }
}
struct IncomeCoverageView:View {
    @Environment(InvestStore.self) private var store
    @State private var owner=""
    @State private var from=JourneyEngine.monthStart(Date())
    @State private var through=Date()
    @State private var confirmed=false
    @State private var saved=false
    private var source:Portfolio {owner.isEmpty ? store.canonicalPortfolio:FamilyLedger.projection(store.canonicalPortfolio,personID:owner)}
    var body:some View {
        Form {
            Section("Complete a história da renda") {
                Text("Confira natureza, valor e vínculo dos registros. Salário e principal resgatado não são renda passiva. Um mês ausente só pode ser tratado como zero depois da confirmação de cobertura.").font(.caption)
                ForEach((store.journey?.receipts ?? []).filter{$0.nature == .unknown || ($0.nature == .passive && $0.assetID==nil) || $0.amount==nil}) {r in NavigationLink(value:JourneyRoute.receipt(r.id)) {ReceiptRow(receipt:r)}}
            }
            Section("Confirmar período por titular") {
                if let f=store.canonicalPortfolio.family {Picker("Titular da cobertura",selection:$owner) {Text("Selecione").tag("");ForEach(f.people.filter{!$0.inactive}) {Text($0.name).tag($0.id)}}}
                DatePicker("De",selection:$from,in:...Date(),displayedComponents:.date)
                DatePicker("Até",selection:$through,in:from...max(from,Date()),displayedComponents:.date)
                Button("Usar últimos 12 meses completos") {let current=JourneyEngine.monthStart(Date());from=JourneyEngine.calendar.date(byAdding:.month,value:-12,to:current)!;through=JourneyEngine.calendar.date(byAdding:.day,value:-1,to:current)!;confirmed=false}
                Toggle("Conferi todos os recebimentos, custos e valores deste período",isOn:$confirmed)
                Text("A confirmação é vinculada aos registros atuais. Importações, exclusões ou mudanças de classificação que alterem o período exigem nova conferência. Na visão familiar todos os titulares precisam ter cobertura.").font(.caption)
                Button("Salvar cobertura") {
                    let digest=JourneyEngine.receiptDigest(source,from:from,through:through)
                    saved=store.update {p in p.journeyState.coverage.append(.init(ownerID:p.family==nil ? nil:owner,from:from,through:through,digest:digest))}
                    if saved {confirmed=false}
                }.disabled(!confirmed || from>through || (store.canonicalPortfolio.family != nil && owner.isEmpty))
                if saved {Text("Cobertura salva para a base conferida.").foregroundStyle(Theme.blue)}
            }
            Section("Histórico de confirmações") {
                ForEach(source.journeyState.coverage.sorted{$0.confirmedAt>$1.confirmedAt}) {c in
                    let valid=c.digest==JourneyEngine.receiptDigest(source,from:c.from,through:c.through)
                    VStack(alignment:.leading) {Text("\(c.from.formatted(date:.numeric,time:.omitted)) a \(c.through.formatted(date:.numeric,time:.omitted))");Text(valid ? "Base preservada":"Base mudou · confira novamente").font(.caption).foregroundStyle(valid ? Theme.blue:Theme.amber)}
                }
            }
        }.navigationTitle("Cobertura do extrato").onAppear {owner=store.editingPersonID ?? ""}.onChange(of:owner) {_,_ in confirmed=false;saved=false}.onChange(of:from) {_,_ in confirmed=false;saved=false}.onChange(of:through) {_,_ in confirmed=false;saved=false}
    }
}
