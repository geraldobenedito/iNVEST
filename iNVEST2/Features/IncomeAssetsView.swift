import SwiftUI
import InvestCore

enum IncomeAssetMode:String,CaseIterable,Sendable {case all="Todos",income="Geram renda",others="Demais bens"}
private enum AssetOwnershipMode:String,CaseIterable,Sendable {case all="Todos",individual="Individuais",joint="Em conjunto"}
struct IncomeAssetsView:View {
    @Environment(InvestStore.self) private var store
    @State private var mode:IncomeAssetMode
    @State private var ownership:AssetOwnershipMode
    @State private var editing:JourneyAsset?
    @State private var selectedKind:IncomeAssetKind?
    @State private var expanded:Set<IncomeAssetKind>=[]
    @State private var data:IncomeAssetBreakdown?
    @State private var preparedKey:SelectionKey?
    private let initialKind: IncomeAssetKind?
    private struct SelectionKey:Equatable {var revision:Int;var scope:FamilyScope;var ready:Bool;var mode:IncomeAssetMode;var ownership:AssetOwnershipMode}
    private var selectionKey:SelectionKey {.init(revision:store.portfolioRevision,scope:store.familyScope,ready:store.journey != nil,mode:mode,ownership:ownership)}
    init(mode:IncomeAssetMode = .all,joint:Bool=false,individual:Bool=false,initialKind:IncomeAssetKind?=nil) {
        _mode=State(initialValue:mode);_ownership=State(initialValue:joint ? .joint:individual ? .individual:.all)
        self.initialKind = initialKind
        _selectedKind = State(initialValue: initialKind)
        _expanded = State(initialValue: Set(initialKind.map { [$0] } ?? []))
    }
    var body:some View {
        ScrollView {LazyVStack(alignment:.leading,spacing:24) {
            PageHeading(eyebrow:"Patrimônio e renda",title:initialKind.flatMap { _ in selectedKind?.title } ?? (mode == .income ? "O que sustenta sua renda.":mode == .others ? "O restante do patrimônio.":"Cada bem, com clareza."),subtitle:"Tipos de bens, patrimônio e renda na visão individual ou familiar selecionada. Bens conjuntos são contados uma única vez.")
            Picker("Papel no patrimônio",selection:$mode) {ForEach(IncomeAssetMode.allCases,id:\.self) {Text($0.rawValue).tag($0)}}.pickerStyle(.segmented)
            if store.canonicalPortfolio.family != nil {Picker("Titularidade",selection:$ownership) {ForEach(AssetOwnershipMode.allCases,id:\.self) {Text($0.rawValue).tag($0)}}.accessibilityIdentifier("income-ownership-filter")}
            if let data,preparedKey==selectionKey {
                let focused = initialKind == nil ? nil : data.groups.first { $0.kind == selectedKind }
                let count = focused?.rows.count ?? data.count
                let unvalued = focused?.unvaluedCount ?? data.unvaluedCount
                let value = focused?.knownValue ?? data.knownValue
                let income = focused == nil ? data.monthlyIncome : focused?.monthlyIncome
                let isPartial = focused?.incomeIsPartial ?? data.incomeIsPartial
                Card {
                    Text("\(count) bens · valor avaliado").font(.subheadline).foregroundStyle(Theme.muted)
                    Text(count>unvalued ? FinancialFormat.money(value):"Sem avaliação").font(.title.bold()).moneyPrivacy(store.hideValues).accessibilityIdentifier("income-assets-total")
                    if let income {Text("Renda bruta estimada: \(FinancialFormat.money(income)) / mês").font(.subheadline).moneyPrivacy(store.hideValues)}
                    Text(focused == nil ? "Valores antes das dívidas. Gráficos e total consideram todos os tipos nesta seleção; o filtro de tipo altera a lista abaixo." : "Valor avaliado deste tipo de bem, antes das dívidas.").font(.caption).foregroundStyle(Theme.muted)
                    if unvalued>0 || isPartial {Label("Há valores ou rendas parciais nesta seleção",systemImage:"exclamationmark.triangle").font(.caption).foregroundStyle(Theme.amber)}
                }
                if data.groups.isEmpty {ContentUnavailableView("Nenhum bem nesta seleção",systemImage:"square.grid.2x2",description:Text("Altere os filtros ou revise o cadastro e a classificação dos bens."))}
                else {
                    if focused == nil {
                        IncomeAssetCharts(data:data,hideValues:store.hideValues,selectedKind:$selectedKind)
                    }
                    HStack {Text("Bens por tipo").font(.title3.bold());Spacer();if selectedKind != nil {Button("Mostrar todos"){selectedKind=nil}.buttonStyle(.bordered).accessibilityIdentifier("income-show-all-types")}}
                    Picker("Tipo de bem",selection:$selectedKind) {
                        Text("Todos os tipos").tag(IncomeAssetKind?.none)
                        ForEach(data.groups){group in Text(group.kind.title).tag(Optional(group.kind))}
                    }.pickerStyle(.menu).buttonStyle(.bordered).accessibilityIdentifier("income-kind-filter")
                    ForEach(data.groups.filter{selectedKind==nil || $0.kind==selectedKind}) {group in
                        groupContent(group)
                    }
                }
            } else {ProgressView("Organizando bens e gráficos…").frame(maxWidth:.infinity).padding()}
            Text("Proventos: recebidos nos 12 meses completos anteriores ÷ 12, ou renda periódica informada. Aluguéis: valor mensal cadastrado × participação. Histórico incompleto é parcial; valorização e devolução de capital não são renda.").font(.caption).foregroundStyle(Theme.muted)
            if let overview=store.journey?.passive {Text("Período dos proventos: \(overview.annualStart.formatted(date:.numeric,time:.omitted)) a \(overview.annualEnd.formatted(date:.numeric,time:.omitted)).").font(.caption).foregroundStyle(Theme.muted)}
        }.padding(.horizontal,20).padding(.top,16).padding(.bottom,28).frame(maxWidth:760).frame(maxWidth:.infinity)}
            .background(Theme.background).foregroundStyle(Theme.ink).navigationTitle("Bens e renda").navigationBarTitleDisplayMode(.inline)
            .task(id:selectionKey) {await prepare()}
            .onChange(of:selectedKind){_,kind in if let kind {expanded.insert(kind)}}
            .sheet(item:$editing) {asset in NavigationStack {AssetPurposeEditor(asset:asset)}}
    }
    private func groupContent(_ group:IncomeAssetGroup)->some View {
        Card {
            Button {if expanded.contains(group.kind){expanded.remove(group.kind)}else{expanded.insert(group.kind)}} label: {
                VStack(alignment:.leading,spacing:12) {
                    HStack(spacing:10) {Label(group.kind.title,systemImage:group.kind.icon).font(.headline);Spacer();Text("\(group.rows.count) bens").font(.caption).foregroundStyle(Theme.muted);Image(systemName:expanded.contains(group.kind) ? "chevron.up":"chevron.down").font(.caption)}
                    HStack {Text(group.hasKnownValue ? FinancialFormat.money(group.knownValue):"Sem avaliação").font(.title3.bold());Spacer();Text(group.monthlyIncome.map{FinancialFormat.money($0)+" / mês"} ?? (group.missingIncomeCount>0 ? "Renda a conferir":"Sem renda estimada")).font(.subheadline)}.moneyPrivacy(store.hideValues)
                    if group.unvaluedCount>0 || group.incomeIsPartial {Text("Valores parciais · confira as avaliações e a cobertura de recebimentos").font(.caption).foregroundStyle(Theme.amber)}
                }.frame(minHeight:44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("income-group-"+group.kind.rawValue).accessibilityValue(expanded.contains(group.kind) ? "Expandido":"Recolhido")
            if expanded.contains(group.kind) {
                LazyVStack(alignment:.leading,spacing:20) {ForEach(group.rows) {row in
                    Divider()
                    IncomeAssetDetail(row:row,isFamily:store.canonicalPortfolio.family != nil,hideValues:store.hideValues){editing=row.asset}
                }}
            }
        }
    }
    @MainActor private func prepare() async {
        let key=selectionKey;data=nil
        guard let assets=store.journey?.passive.assets else{return}
        let mode=mode,ownership=ownership, includesCash = initialKind == nil
        let prepared=await Task.detached(priority:.userInitiated) {
            IncomeAssetBreakdownEngine.build(assets.filter {row in
                (includesCash || !row.asset.isCash) && (mode == .all || (mode == .income ? row.asset.purpose == .distributes:row.asset.purpose != .distributes)) && (ownership == .all || (ownership == .joint ? row.isJoint:!row.isJoint))
            })
        }.value
        guard !Task.isCancelled,key==selectionKey else{return}
        data=prepared;preparedKey=key
        if let kind=selectedKind,!prepared.groups.contains(where:{$0.kind==kind}) {selectedKind=nil}
    }
}
private struct IncomeAssetDetail:View {
    let row:PassiveAsset
    let isFamily:Bool
    let hideValues:Bool
    let edit:()->Void
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text(row.asset.name).font(.headline)
            Tag(text:row.kind.title,color:Theme.incomeColor(row.kind))
            HStack {Text(row.asset.purpose.title);Spacer();Text(row.asset.value.map(FinancialFormat.money) ?? "Sem avaliação").fontWeight(.semibold)}.font(.subheadline).moneyPrivacy(hideValues)
            if isFamily {
                Label(row.isJoint ? "Bem da família · adquirido em conjunto":"Bem individual",systemImage:row.isJoint ? "person.2":"person").font(.caption.bold()).foregroundStyle(Theme.blue)
                Text(row.ownership).font(.caption).foregroundStyle(Theme.muted)
            }
            if row.asset.purpose == .distributes {
                Text("Renda estimada: \(row.monthlyIncome.map(FinancialFormat.money) ?? "a conferir") / mês").font(.subheadline).moneyPrivacy(hideValues)
                Text(row.method).font(.caption).foregroundStyle(Theme.muted)
                if row.incomeIsPartial {Text("Histórico parcial ou renda a conferir").font(.caption).foregroundStyle(Theme.amber)}
                if let rate=row.monthlyRate {Text("\(FinancialFormat.number(rate))% ao mês · \(FinancialFormat.number(rate*12))% ao ano equivalente").font(.caption).moneyPrivacy(hideValues)}
            }
            if let date=row.asset.asOf {Text("Avaliação: \(date.formatted(date:.numeric,time:.omitted))").font(.caption).foregroundStyle(Theme.muted)}
            Button("Revisar o papel deste bem",action:edit).buttonStyle(ActionSurfaceStyle())
        }
    }
}
