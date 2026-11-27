import SwiftUI
import InvestCore
struct CostReviewView: View {
    @Environment(InvestStore.self) private var store
    let symbol: String
    var initialOwnerID:String?
    @State private var ownerID=""
    private var calculationPortfolio:Portfolio {store.canonicalPortfolio.family == nil ? store.portfolio:FamilyLedger.projection(store.canonicalPortfolio,personID:ownerID.isEmpty ? (store.myPersonID ?? ""):ownerID)}
    var result: CostBasisResult { CostBasisEngine.reconciled(symbol:symbol,portfolio:calculationPortfolio) }
    var body: some View {
        List {
            if let family=store.canonicalPortfolio.family {
                Section("Custo por titular") {
                    Picker("Titular",selection:$ownerID) {ForEach(family.people.filter{!$0.inactive}) {Text($0.name).tag($0.id)}}
                    Text("Preço médio é separado por titular, mesmo na visão familiar.").font(.caption)
                }
            }
            Section("Custo remanescente consolidado") {
                Text(result.average.map(FinancialFormat.money) ?? "Preço médio indisponível").font(.title.bold()).moneyPrivacy(store.hideValues)
                Text("Quantidade apurada: \(FinancialFormat.number(result.quantity,digits:6))")
                Text("Custo: \(FinancialFormat.money(result.cost))").moneyPrivacy(store.hideValues)
                if result.issues.isEmpty, let total=Optional(calculationPortfolio.positions.filter{$0.symbol == symbol}),total.allSatisfy({$0.marketValue != nil}) {
                    Text("Resultado não realizado: \(FinancialFormat.money(total.compactMap(\.marketValue).reduce(0,+)-result.cost))").moneyPrivacy(store.hideValues)
                }
                Text("Taxas não disponíveis nos extratos precisam ser informadas. Não representa apuração de impostos. Transferências e eventos exigem conciliação explícita.").font(.caption)
                ForEach(result.issues,id:\.self) { Text($0).font(.caption).foregroundStyle(Theme.amber) }
            }
            Section {
                NavigationLink("Informar saldo inicial ou evento") { CostEventEditor(symbol:symbol,ownerID:ownerID.isEmpty ? nil:ownerID) }
                NavigationLink("Importar movimentações e negociações B3") { ImportView() }
            }
            Section("Movimentações para conferir") {
                ForEach(calculationPortfolio.movements.filter{$0.symbol == symbol && $0.kind != .income}) { row in
                    NavigationLink { CostEventEditor(symbol:symbol,ownerID:ownerID.isEmpty ? nil:ownerID,movement:row) } label: { VStack(alignment:.leading) { Text(row.description);Text(row.date.formatted(date:.numeric,time:.omitted)).font(.caption) } }
                }
            }
            Section("Ajustes confirmados por você") {
                ForEach(calculationPortfolio.wealthState.costEvents.filter{$0.symbol == symbol}) { event in
                    NavigationLink { CostEventEditor(symbol:symbol,ownerID:ownerID.isEmpty ? nil:ownerID,initial:event) } label: { Text("\(event.kind.rawValue) · \(event.date.formatted(date:.numeric,time:.omitted))") }
                }
            }
        }.navigationTitle("Preço médio · \(symbol)").onAppear {ownerID=initialOwnerID ?? store.editingPersonID ?? ""}
    }
}
struct CostEventEditor: View {
    @Environment(InvestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let symbol: String
    var ownerID:String?
    private var ownerPortfolio:Portfolio {ownerID.map{FamilyLedger.projection(store.canonicalPortfolio,personID:$0)} ?? store.portfolio}
    var movement: Movement?
    var initial: CostEvent?
    @State private var event=CostEvent()
    @State private var invalid=false
    @State private var confirmDelete=false
    var body: some View {
        Form {
            Picker("Evento",selection:$event.kind) { ForEach(CostEventKind.allCases,id:\.self) { Text(title($0)).tag($0) } }
            DatePicker("Data",selection:$event.date,in:...Date(),displayedComponents:.date)
            TextField(event.kind == .split ? "Fator (2 para desdobramento 1:2)" : "Quantidade",value:$event.quantity,format:.number).keyboardType(.decimalPad)
            MoneyField("Custo total / valor da amortização",value:$event.amount)
            MoneyField("Despesas conhecidas da aquisição",value:$event.fees)
            Text("Saldo inicial é a quantidade e o custo total já existentes nessa data. O histórico até essa data será substituído apenas para o cálculo de custo. Transferência preserva o custo; desdobramento usa o fator informado. Bonificação exige o custo atribuído pelo emissor.").font(.caption)
            if invalid { Text("Revise quantidade e valores.").foregroundStyle(.red) }
            Button("Confirmar conciliação") {
                guard event.kind != .review,event.quantity >= 0,event.amount >= 0,event.fees >= 0 else {invalid=true;return}
                event.symbol=symbol
                if store.update(ownerID:ownerID,{p in var w=p.wealthState;w.costEvents.removeAll { $0.id == event.id || (event.sourceID != nil && $0.sourceID == event.sourceID) };w.costEvents.append(event);p.wealthState=w}) {dismiss()}
            }
            if ownerPortfolio.wealthState.costEvents.contains(where:{$0.id==event.id}) {
                Button("Remover ajuste",role:.destructive) {confirmDelete=true}
            }
        }.confirmationDialog("Remover este ajuste de custo?",isPresented:$confirmDelete,titleVisibility:.visible) {
            Button("Remover ajuste",role:.destructive) {
                if store.update(ownerID:ownerID,{p in var w=p.wealthState;w.costEvents.removeAll{$0.id==event.id};p.wealthState=w}) {dismiss()}
            }
        }.navigationTitle("Conferir evento").onAppear {
            if let initial {event=initial}
            else if let row=movement,let existing=ownerPortfolio.wealthState.costEvents.first(where:{$0.sourceID==row.id}) {event=existing}
            else if let row=movement { event.sourceID=row.id;event.symbol=symbol;event.date=row.date;event.quantity=row.quantity;event.amount=row.amount ?? 0;event.kind=row.kind == .buy ? .buy : row.kind == .sell ? .sell : .review }
        }
    }
    private func title(_ kind:CostEventKind)->String { switch kind {case .review:"Escolha o evento correto";case .opening:"Saldo inicial";case .buy:"Compra";case .sell:"Venda";case .transfer:"Transferência de custódia";case .split:"Desdobramento / grupamento";case .bonus:"Bonificação / subscrição";case .amortization:"Amortização de capital"} }
}
