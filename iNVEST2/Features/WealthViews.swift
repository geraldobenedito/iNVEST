import SwiftUI
import Charts
import InvestCore

struct WealthEntryEditor: View {
    @Environment(InvestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let kind: String
    @State var property = PropertyAsset()
    @State var liability = Liability()
    @State var entry = CashEntry()
    @State private var message: String?
    @State private var confirmDelete = false
    @State private var ownerID=""
    @State private var jointlyOwned=false
    @State private var shares:[String:Decimal]=[:]
    @State private var sourceAsset=""
    @State private var receiptNature:ReceiptNature = .unknown
    @State private var sourceLoaded=false
    private var recordKey:String {kind == "Imóvel" ? "property:"+property.id.uuidString:kind == "Dívida" ? "liability:"+liability.id.uuidString:"entry:"+entry.id.uuidString}
    private var isNew:Bool {store.canonicalPortfolio.family?.assignments[recordKey]==nil}
    private var name: Binding<String> { kind == "Imóvel" ? $property.name : kind == "Dívida" ? $liability.name : $entry.name }
    var body: some View {
        Form {
            if let family=store.canonicalPortfolio.family {
                if isNew {
                    Section("De quem é este registro?") {
                        Toggle("Dividir entre integrantes",isOn:$jointlyOwned)
                        if jointlyOwned {
                            ForEach(family.people.filter{!$0.inactive}) {person in
                                TextField("\(person.name) (%)",value:Binding(get:{shares[person.id] ?? 0},set:{shares[person.id]=$0}),format:.number).keyboardType(.decimalPad)
                            }
                            Text("Divida 100% do valor que você está declarando. A dívida e a renda têm participações próprias, independentes das do imóvel.").font(.caption)
                        } else {
                            Picker("Titular",selection:$ownerID) {
                                Text("Escolha uma pessoa").tag("")
                                ForEach(family.people.filter{!$0.inactive}) {Text($0.name).tag($0.id)}
                            }
                        }
                    }
                }else{
                    FamilyEditNotice(key:recordKey)
                    if let record=(try? FamilyLedger.entities(store.canonicalPortfolio))?[recordKey] {NavigationLink("Revisar titularidade deste bem") {FamilyOwnershipEditor(record:record)}}
                }
            }
            TextField("Identificação",text:name)
            if kind == "Imóvel" {
                Picker("Tipo",selection:$property.kind) { ForEach(["Imóvel","Casa","Apartamento","Lote","Terreno","Comercial"],id:\.self) { Text($0) } }
                Picker("Finalidade",selection:$property.purpose) { ForEach(["Aluguel","Moradia","Sem receita","Outro uso"],id:\.self) { Text($0) } }
                money("Valor estimado do imóvel inteiro",$property.value)
                TextField(store.canonicalPortfolio.family == nil ? "Sua participação (%)":"Participação declarada no imóvel (%)",value:$property.ownership,format:.number).keyboardType(.decimalPad)
                DatePicker("Data da avaliação",selection:$property.asOf,in:...Date(),displayedComponents:.date)
                if property.purpose == "Aluguel" {
                    Toggle("Imóvel ocupado",isOn:$property.occupied)
                    money("Aluguel mensal do imóvel inteiro",$property.rentalAmount)
                    if let start = property.leaseStart {
                        DatePicker("Início da locação", selection: Binding(
                            get: { property.leaseStart ?? start },
                            set: { property.leaseStart = JourneyEngine.calendar.startOfDay(for: $0) }
                        ), displayedComponents: .date)
                        .environment(\.timeZone, JourneyEngine.calendar.timeZone)
                        .accessibilityIdentifier("property-lease-start")
                        Toggle("Vigência com data de término", isOn: Binding(
                            get: { property.leaseEnd != nil },
                            set: { property.leaseEnd = $0 ? max(start, JourneyEngine.calendar.startOfDay(for: Date())) : nil }
                        ))
                        if property.leaseEnd != nil {
                            DatePicker("Término da locação", selection: Binding(
                                get: { max(start, property.leaseEnd ?? start) },
                                set: { property.leaseEnd = JourneyEngine.calendar.startOfDay(for: $0) }
                            ), in: start..., displayedComponents: .date)
                            .environment(\.timeZone, JourneyEngine.calendar.timeZone)
                        }
                    } else {
                        Button("Informar início da locação", systemImage: "calendar.badge.plus") {
                            property.leaseStart = JourneyEngine.calendar.startOfDay(for: Date())
                        }
                    }
                    Text("A estimativa mensal considera apenas locações vigentes. Sem data de término, a vigência é indeterminada.").font(.caption)
                    Text("Sua participação no contrato entra na renda recorrente estimada. Se houver lançamentos recorrentes vinculados, usamos esses valores e suas participações uma única vez. O recebimento efetivo é registrado no extrato.").font(.caption)
                    Stepper("Vencimento no dia \(property.dueDay)",value:$property.dueDay,in:1...31)
                    TextField("Regra de reajuste",text:$property.adjustment)
                    Picker("Responsável pelos encargos",selection:$property.chargesPaidBy) { ForEach(["Proprietário","Inquilino","Divididos"],id:\.self) {Text($0)} }
                }
                Text("O imóvel compõe o patrimônio. Seu valor não é contado como dinheiro disponível para investir.").font(.caption)
            } else if kind == "Dívida" {
                money("Sua parcela do saldo devedor",$liability.balance)
                DatePicker("Data do saldo",selection:$liability.asOf,in:...Date(),displayedComponents:.date)
                propertyPicker($liability.propertyID)
                Text("Informe somente a dívida sob sua responsabilidade, já considerando eventual copropriedade.").font(.caption)
            } else {
                Toggle("É uma despesa",isOn:$entry.isExpense)
                money("Valor",$entry.amount)
                DatePicker("Data do recebimento, pagamento ou previsão",selection:$entry.date,displayedComponents:.date)
                Toggle("Já recebido / pago",isOn:$entry.received)
                Toggle("Recorrente",isOn:$entry.recurring)
                if entry.recurring {
                    Toggle("Tem término",isOn:Binding(get:{entry.endDate != nil},set:{entry.endDate=$0 ? max(Date(),entry.date):nil}))
                    if entry.endDate != nil { DatePicker("Término",selection:Binding(get:{entry.endDate ?? entry.date},set:{entry.endDate=$0}),in:entry.date...,displayedComponents:.date) }
                }
                if entry.recurring { Toggle("Valor anual (provisão mensal de 1/12)",isOn:$entry.annual) }
                Picker("Qual bem gera esta renda ou custo?",selection:Binding(get:{sourceAsset},set:{new in
                    sourceAsset=new;entry.propertyID=new.hasPrefix("property:") ? UUID(uuidString:String(new.dropFirst(9))):nil
                    if !new.isEmpty {receiptNature=store.portfolio.wealthState.properties.first{$0.id==entry.propertyID}?.purpose=="Moradia" ? .active:.passive}
                })) {
                    Text("Outra origem / sem vínculo").tag("")
                    ForEach(store.portfolio.positions) {Text($0.symbol+" · "+$0.institution).tag("position:"+$0.id)}
                    ForEach(store.portfolio.wealthState.properties) {Text($0.name).tag("property:"+$0.id.uuidString)}
                }
                Picker("Natureza",selection:$receiptNature) {ForEach([ReceiptNature.passive,.active,.capital,.unknown],id:\.self) {Text($0.title).tag($0)}}
                Text("Dividendos, juros e aluguéis são renda passiva. Resgates e devoluções do capital investido ficam separados.").font(.caption)
                Text("O lançamento realizado entra uma única vez no mês da data. A recorrência é uma estimativa separada e não cria recebimentos futuros.").font(.caption)
            }
            if let message { Text(message).foregroundStyle(.red) }
            Button("Salvar") { save() }.buttonStyle(.borderedProminent)
            Button("Excluir registro",role:.destructive) {confirmDelete=true}
        }.confirmationDialog("Excluir este registro?",isPresented:$confirmDelete,titleVisibility:.visible) {
            Button("Excluir",role:.destructive) {
                if store.update({p in
                    var w=p.wealthState
                    if kind == "Imóvel" {
                        guard !w.liabilities.contains(where:{$0.propertyID==property.id}),!w.entries.contains(where:{$0.propertyID==property.id}) else {throw JournalError.conflict}
                        w.properties.removeAll{$0.id==property.id}
                    } else if kind == "Dívida" {w.liabilities.removeAll{$0.id==liability.id}}
                    else {w.entries.removeAll{$0.id==entry.id}}
                    p.wealthState=w
                }) {dismiss()}
            }

        }.onAppear {
            guard !sourceLoaded else{return};sourceLoaded=true
            let policy=store.canonicalPortfolio.journeyState.receipts.first{$0.id=="entry:"+entry.id.uuidString}
            sourceAsset=policy?.assetID ?? entry.propertyID.map{"property:"+$0.uuidString} ?? ""
            receiptNature=policy?.nature ?? (entry.propertyID==nil ? .unknown:store.portfolio.wealthState.properties.first{$0.id==entry.propertyID}?.purpose=="Moradia" ? .active:.passive)
        }.navigationTitle(kind).toolbar { ToolbarItem(placement:.cancellationAction) { Button("Fechar") { dismiss() } } }
    }
    private func money(_ title:String,_ value:Binding<Decimal>) -> some View {
        MoneyField(title,value:value)
    }
    private func propertyPicker(_ value:Binding<UUID?>) -> some View {
        Picker("Imóvel vinculado",selection:value) { Text("Nenhum").tag(UUID?.none); ForEach(store.portfolio.wealthState.properties) { Text($0.name).tag(Optional($0.id)) } }
    }
    private func save() {
        let allocations=jointlyOwned ? shares.filter{$0.value>0}.map{FamilyShare($0.key,$0.value)}:ownerID.isEmpty ? []:[FamilyShare(ownerID,100)]
        if store.canonicalPortfolio.family != nil,isNew,allocations.isEmpty || allocations.map(\.percent).reduce(0,+) != 100 || allocations.contains(where:{$0.percent>100}) {message="Confirme o titular ou participações que somem 100%.";return}
        guard !name.wrappedValue.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { message="Informe uma identificação."; return }
        guard kind != "Imóvel" || (property.value >= 0 && property.ownership > 0 && property.ownership <= 100 && property.rentalAmount>=0), kind != "Dívida" || liability.balance >= 0, kind == "Imóvel" || kind == "Dívida" || entry.amount > 0 else { message="Revise valores e participação."; return }
        if kind == "Imóvel", property.purpose == "Aluguel" {
            if property.rentalAmount > 0, property.leaseStart == nil {
                message = "Informe a data de início da locação."
                return
            }
            if let start = property.leaseStart, let end = property.leaseEnd,
               JourneyEngine.calendar.startOfDay(for: end) < JourneyEngine.calendar.startOfDay(for: start) {
                message = "A data de término deve ser igual ou posterior ao início da locação."
                return
            }
        }
        guard kind == "Imóvel" || kind == "Dívida" || !entry.received || entry.date <= Date() else { message="Um lançamento futuro precisa permanecer previsto.";return }
        if store.update({ p in
            var w=p.wealthState
            if kind == "Imóvel" { w.properties.removeAll { $0.id == property.id }; w.properties.append(property) }
            else if kind == "Dívida" { w.liabilities.removeAll { $0.id == liability.id }; w.liabilities.append(liability) }
            else {
                w.entries.removeAll { $0.id == entry.id };w.entries.append(entry)
                p.journeyState.receipts.removeAll{$0.id=="entry:"+entry.id.uuidString}
                p.journeyState.receipts.append(.init(id:"entry:"+entry.id.uuidString,nature:receiptNature,assetID:sourceAsset.isEmpty ? nil:sourceAsset))
            }
            p.wealthState=w
            if p.family != nil,isNew {p.family?.assignments[recordKey]=allocations}
        }) { dismiss() }
    }
}

struct WealthEvolutionView: View {
    @Environment(InvestStore.self) private var store
    @State private var benchmarks: Benchmarks?

    private struct BenchmarkValue {
        let change: Decimal
        let lastDate: Date
    }

    private struct Benchmarks {
        let window: DateInterval
        let ipca: BenchmarkValue?
        let cdi: BenchmarkValue?
        let failure: String?
    }

    var body: some View {
        let portfolio = store.portfolio
        let first = portfolio.history.min { $0.date < $1.date }
        let last = portfolio.history.max { $0.date < $1.date }
        let window: DateInterval? = if let first, let last, first.date < last.date {
            DateInterval(start: first.date, end: last.date)
        } else { nil }
        List {
            Section {
                PortfolioOverview(portfolio: portfolio, hideValues: store.hideValues,
                                  onTogglePrivacy: { store.hideValues.toggle() },
                                  netWorthTitle: store.netWorthTitle, wealth: store.journey?.wealth,
                                  wealthHistory: store.wealthHistory, isLoadingWealthHistory: store.isLoadingWealthHistory,
                                  importPoints: PortfolioTimeline.importPoints(in: store.canonicalPortfolio, scope: store.familyScope))
            }
            Section { NavigationLink("Calcular desempenho com fluxos conferidos") { PerformanceCalculatorView() } }
            Section("Índices no período dos extratos") {
                if let window, let last {
                    if let benchmarks, benchmarks.window == window {
                        if let ipca = benchmarks.ipca {
                            Text("IPCA: \(FinancialFormat.number(ipca.change * 100))%")
                            Text("Saldo do último extrato ajustado pelo IPCA disponível: \(FinancialFormat.money(last.total / (1 + ipca.change)))")
                                .moneyPrivacy(store.hideValues)
                            Text("Última referência IPCA: \(ipca.lastDate.formatted(date: .numeric, time: .omitted))").font(.caption)
                        }
                        if let cdi = benchmarks.cdi { Text("CDI: \(FinancialFormat.number(cdi.change * 100))%") }
                        if let failure = benchmarks.failure {
                            Text(failure).foregroundStyle(Theme.amber)
                        } else {
                            if benchmarks.ipca == nil { Text("IPCA: sem mês completo publicado no período.").font(.caption) }
                            if benchmarks.cdi == nil { Text("CDI: sem dados publicados no período.").font(.caption) }
                        }
                    } else {
                        ProgressView("Consultando IPCA e CDI…")
                    }
                    Text("Fonte dos índices: Banco Central. O ajuste pelo IPCA considera somente os meses completos publicados.").font(.caption)
                } else { Text("IPCA e CDI aparecem quando há extratos de pelo menos duas datas.") }
            }
        }.navigationTitle("Evolução").task(id: window) {
            guard let window, benchmarks?.window != window else { return }
            let client = MarketClient()
            async let inflation = try? client.benchmark(series: 433, from: window.start, to: window.end)
            async let interest = try? client.benchmark(series: 12, from: window.start, to: window.end)
            let (ipca, cdi) = await (inflation, interest)
            guard !Task.isCancelled else { return }
            let failure: String? = switch (ipca, cdi) {
            case (nil, nil): "Não foi possível consultar os índices."
            case (nil, _): "Não foi possível consultar o IPCA."
            case (_, nil): "Não foi possível consultar o CDI."
            default: nil
            }
            func accumulated(_ points: [IndicatorPoint]?) -> BenchmarkValue? {
                guard let points, let last = points.last else { return nil }
                return .init(change: BenchmarkEngine.compound(points.map(\.value)), lastDate: last.date)
            }
            benchmarks = .init(window: window, ipca: accumulated(ipca), cdi: accumulated(cdi), failure: failure)
        }
    }
}

struct PerformanceCalculatorView: View {
    @State private var startDate=Calendar.current.date(byAdding:.year,value:-1,to:Date())!
    @State private var endDate=Date()
    @State private var start: Decimal=0
    @State private var end: Decimal=0
    @State private var complete=false
    @State private var flows:[CashEntry]=[]
    @State private var cdi:Decimal?
    @State private var ipca:Decimal?
    @State private var error:String?
    private var result:Decimal? {
        guard complete,endDate>startDate,start>=0,end>=0,flows.allSatisfy({$0.date>=startDate && $0.date<=endDate && $0.amount>0}) else{return nil}
        return BenchmarkEngine.dietz(start:start,end:end,flows:flows.map { (amount:$0.amount*($0.isExpense ? -1:1),weight:Decimal(endDate.timeIntervalSince($0.date)/endDate.timeIntervalSince(startDate))) })
    }
    var body:some View {
        Form {
            Section("Mesmo conjunto de investimentos e caixa") {
                DatePicker("Início",selection:$startDate,in:...Date(),displayedComponents:.date)
                MoneyField("Avaliação inicial incluindo caixa",value:$start)
                DatePicker("Fim",selection:$endDate,in:...Date(),displayedComponents:.date)
                MoneyField("Avaliação final incluindo caixa",value:$end)
                Text("Informe avaliações completas do mesmo conjunto financeiro. Imóveis ficam fora desta comparação. Preços ajustados que já incluem proventos não podem ser somados de novo aos recebimentos.").font(.caption)
            }
            Section("Aportes e retiradas externos") {
                ForEach($flows) { $flow in
                    DatePicker("Data do fluxo",selection:$flow.date,in:startDate...max(startDate,endDate),displayedComponents:.date)
                    MoneyField("Valor",value:$flow.amount)
                    Toggle("Retirada",isOn:$flow.isExpense)
                    Button("Remover fluxo",role:.destructive) { flows.removeAll{$0.id==flow.id} }
                }
                Button("Adicionar fluxo") { var f=CashEntry();f.date=endDate;flows.append(f) }
                Text("Compra e venda dentro da carteira não são aportes ou retiradas. Dividendos retidos no caixa são resultado; dividendos retirados exigem também o registro da retirada.").font(.caption)
                Toggle("Confirmei avaliações e todos os fluxos",isOn:$complete)
            }
            Section("Rentabilidade estimada · Modified Dietz") {
                if let result {
                    Text("Carteira: \(FinancialFormat.number(result*100))%")
                    if let cdi {Text("CDI: \(FinancialFormat.number(cdi*100))%")}
                    if let ipca {Text("IPCA: \(FinancialFormat.number(ipca*100))%");Text("Retorno real estimado: \(FinancialFormat.number(((1+result)/(1+ipca)-1)*100))%")}
                    Button("Comparar índices no período") { Task { await compare() } }
                } else { Text("Informe os valores, confira os fluxos e confirme a cobertura. Uma base sem capital não permite o cálculo.") }
                if let error {Text(error).foregroundStyle(Theme.amber)}
                Text("Simulação independente: estes campos não alteram sua carteira. IPCA considera meses completos publicados. Datas diferentes de cobertura são identificadas na consulta.").font(.caption)
            }
        }.navigationTitle("Desempenho financeiro").onChange(of:startDate) {_,_ in invalidate()}.onChange(of:endDate) {_,_ in invalidate()}
    }
    private func invalidate(){complete=false;cdi=nil;ipca=nil}
    private func compare() async {
        cdi=nil;ipca=nil;error=nil
        do {
            let client=MarketClient();let daily=try await client.benchmark(series:12,from:startDate,to:endDate)
            let monthly=try await client.benchmark(series:433,from:startDate,to:endDate)
            guard !daily.isEmpty,!monthly.isEmpty else {error="Sem cobertura suficiente para os dois índices.";return}
            // Do not claim a same-period comparison when monthly endpoints differ.
            let calendar=MarketClient.brazilCalendar
            let first=calendar.dateInterval(of:.month,for:startDate)!.start
            let endMonth=calendar.dateInterval(of:.month,for:endDate)!.start
            guard calendar.isDate(startDate,inSameDayAs:first),calendar.isDate(endDate,inSameDayAs:endMonth), monthly.count == calendar.dateComponents([.month],from:first,to:endMonth).month else {error="Para comparar IPCA e CDI no mesmo período, use o primeiro dia de dois meses com IPCA já publicado.";return}
            cdi=BenchmarkEngine.compound(daily.map(\.value));ipca=BenchmarkEngine.compound(monthly.map(\.value))
        }catch{self.error=error.localizedDescription}
    }
}
