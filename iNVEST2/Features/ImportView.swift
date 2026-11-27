import SwiftUI
import UniformTypeIdentifiers
import InvestCore

struct ImportView: View {
    @Environment(InvestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var selectFile = false
    @State private var provider:ImportProvider = .b3
    @State private var ubsSymbol=""
    @State private var ubsMarket="NYSE"
    @State private var ubsAccount=""
    @State private var choices:[String:String]=[:]
    @State private var confirmJoint=false
    @State private var removeAbsent=false
    @State private var review:ImportReviewPlan?
    @State private var reviewRevision=0
    @State private var ownerID:String?
    @State private var expanded:Set<ImportReviewGroup>=[]
    @State private var resolving:ImportResolutionItem?
    @State private var preparing=false
    @State private var saving=false
    @State private var asOf = Date()
    @State private var preview: ImportPreview?
    @State private var excluded: Set<String> = []
    @State private var loading = false
    @State private var error: String?
    private struct ReviewKey:Equatable {var file:String?;var owner:String?;var revision:Int}
    private var reviewKey:ReviewKey {.init(file:preview?.fingerprint,owner:ownerID,revision:store.portfolioRevision)}
    var body: some View {
        NavigationStack {
            ScrollView { LazyVStack(alignment:.leading,spacing:20) {
                if preview==nil {
                    PageHeading(eyebrow:"1 de 2 · Escolher arquivo",title:"Traga sua carteira.",subtitle:"Importe posições da B3, XP ou UBS. Movimentações e negociações são aceitas no formato B3.")
                } else {
                    VStack(alignment:.leading,spacing:8) {
                        Text("Resumo da importação").font(.title2.bold())
                        Text("As correspondências seguras já estão prontas. Importe de uma vez ou abra um grupo para conferir.").font(.subheadline).foregroundStyle(Theme.muted)
                    }
                }
                if let family=store.canonicalPortfolio.family {
                    Card {
                        Text("De quem é este extrato?").font(.headline)
                        Picker("Titular obrigatório",selection:Binding(get:{ownerID ?? ""},set:{ownerID=$0.isEmpty ? nil:$0})) {
                            Text("Escolha o titular").tag("")
                            ForEach(family.people.filter{!$0.inactive}) {person in Text(person.name).tag(person.id)}
                        }.accessibilityIdentifier("import-owner")
                        Text("A importação considera somente este titular. Bens de outras pessoas, contas e instituições são preservados.").font(.caption)
                    }
                }
                if preview != nil {
                    if preparing {ProgressView("Organizando os grupos…").frame(maxWidth:.infinity).padding()}
                    else if let review {previewContent(review)}
                    else if store.canonicalPortfolio.family != nil && ownerID==nil {Text("Escolha o titular para organizar este extrato.").foregroundStyle(Theme.muted)}
                } else {
                    Card {
                        Text("Qual é a instituição?").font(.headline)
                        Picker("Instituição do arquivo",selection:$provider) {
                            ForEach(ImportProvider.allCases,id:\.self) {Text($0.title).tag($0)}
                        }.accessibilityIdentifier("import-provider").disabled(loading)
                        if provider == .b3 {
                            Text("Na Área do Investidor, exporte Posição, Movimentação ou Negociação em XLSX ou CSV.").font(.subheadline)
                            Link("Abrir Área do Investidor B3 ↗",destination:URL(string:"https://investidor.b3.com.br")!).buttonStyle(ActionSurfaceStyle())
                        } else if provider == .xp {
                            Text("Exporte Posição Detalhada em Excel (.xlsx) na XP. A data-base é lida do cabeçalho. Previsões de proventos e custódia remunerada não serão somadas novamente.").font(.subheadline)
                        } else {
                            Text("Exporte Holdings da UBS em XLS (tabela HTML) ou XLSX. O arquivo não identifica a empresa: confirme o ativo abaixo. Concessões futuras de RSU não entram no patrimônio.").font(.subheadline)
                            Text("Identifique a ação e a conta UBS").font(.headline)
                            TextField("Ticker da ação (ex.: ACN)",text:$ubsSymbol).textInputAutocapitalization(.characters).autocorrectionDisabled().accessibilityIdentifier("import-ubs-symbol")
                            TextField("Nome da conta (ex.: UBS pessoal)",text:$ubsAccount).accessibilityIdentifier("import-ubs-account")
                            Text("O arquivo não informa a conta. Use sempre o mesmo nome nas próximas importações desta conta; nomes distintos separam suas contas UBS.").font(.caption).foregroundStyle(Theme.muted)
                            Picker("Mercado",selection:$ubsMarket) {Text("NYSE").tag("NYSE");Text("NASDAQ").tag("NASDAQ")}
                            Text("Use a ação original, como NYSE: ACN (Accenture). Um BDR representa outro instrumento.").font(.caption).foregroundStyle(Theme.muted)
                        }
                        Divider()
                        DatePicker("Data-base da posição",selection:$asOf,in:...Date(),displayedComponents:.date)
                        Text("Confira a data de referência dos valores. A XP usa a data do cabeçalho quando disponível. Na UBS, informe a data de referência.").font(.caption).foregroundStyle(Theme.muted)
                    }
                    PrimaryButton(title: loading ? "Lendo arquivo…" : "Selecionar extrato", icon: "doc.badge.arrow.up") { selectFile = true }.disabled(loading || (provider == .ubs && (ubsSymbol.trimmingCharacters(in:.whitespaces).isEmpty || ubsAccount.trimmingCharacters(in:.whitespaces).isEmpty)))
                    if loading { ProgressView().frame(maxWidth: .infinity) }
                    Card {
                        Label("Importação no dispositivo", systemImage: "lock.shield").font(.subheadline.bold())
                        Text("Você revisa os registros antes de confirmar. O app não pede sua senha da corretora e não envia o arquivo do extrato a um servidor. Em Família, os registros confirmados são sincronizados pelo iCloud.").font(.subheadline).foregroundStyle(Theme.muted)
                        Text("Para atualizar a carteira depois, importe um novo extrato.").font(.caption).foregroundStyle(Theme.muted)
                    }
                }
                if let error { Text(error).font(.subheadline).foregroundStyle(.red) }
            }.padding(.horizontal,20).padding(.vertical,16).frame(maxWidth:760).frame(maxWidth:.infinity) }.background(Theme.background).foregroundStyle(Theme.ink).navigationTitle("Importar investimentos").navigationBarTitleDisplayMode(.inline)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if let review,!preparing { confirmation(review) }
                }
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() }.disabled(saving) } }
                .task(id:reviewKey) {await prepareReview()}
                .task {
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("--ui-testing"),ProcessInfo.processInfo.arguments.contains("--import-review-demo") {preview=ImportReviewFixture.preview}
                    #endif
                }
                .sheet(item:$resolving) {item in ImportResolutionView(match:item.match,current:choices[item.id]) {choice in choices[item.id]=choice;if choice != nil {excluded.remove(item.id)}}}
                .interactiveDismissDisabled(saving)
                .disabled(saving)
                .fileImporter(isPresented: $selectFile, allowedContentTypes: [.commaSeparatedText, UTType(filenameExtension: "xlsx")!,UTType(filenameExtension:"xls")!]) { result in
                    switch result {
                    case .failure(let error): self.error = error.localizedDescription
                    case .success(let url): read(url)
                    }
                }
        }
    }
    @ViewBuilder private func previewContent(_ plan:ImportReviewPlan)->some View {
        Card {
            Label(plan.preview.filename,systemImage:"doc.text").font(.subheadline.bold())
            Text("Data-base: \(plan.preview.asOf.formatted(date:.numeric,time:.omitted))").font(.caption).foregroundStyle(Theme.muted)
            if plan.preview.isPosition {
                Text("Atualiza os conhecidos e adiciona os novos, sem somar a mesma posição novamente.").font(.caption).foregroundStyle(Theme.muted)
            } else {Text("Eventos novos serão acrescentados ao histórico. Os já conhecidos são reconhecidos sem duplicar; a custódia não muda.").font(.subheadline)}
        }
        if plan.alreadyImported {Label("Este arquivo já foi importado. Não haverá alterações.",systemImage:"checkmark.circle").foregroundStyle(Theme.blue)}
        else if plan.hasPreviousParser {Text("Arquivo conhecido: confira as posições ou os eventos reconhecidos nesta revisão.").font(.subheadline).foregroundStyle(Theme.blue)}
        ForEach(ImportReviewGroup.allCases) {group in
            if let items=plan.groups[group],!items.isEmpty {
                reviewGroup(group,items:items,plan:plan)
            }
        }
        if !plan.preview.movements.isEmpty {
            Card {DisclosureGroup("\(plan.preview.movements.count) movimentações no histórico") {
                ForEach(Array(plan.preview.movements.prefix(8))) {movement in
                    HStack {VStack(alignment:.leading) {Text(movement.symbol).font(.subheadline.bold());Text(movement.description).font(.caption).foregroundStyle(Theme.muted)};Spacer();Text(movement.amount.map(FinancialFormat.money) ?? "Sem valor financeiro").font(.subheadline)}
                }
                if plan.preview.movements.count>8 {Text("Todos os eventos serão mantidos no histórico.").font(.caption)}
            }}
        }
        if !plan.preview.warnings.isEmpty {
            Card {DisclosureGroup("\(plan.preview.warnings.count) observações do arquivo") {ForEach(Array(plan.preview.warnings.enumerated()),id:\.offset) {_,warning in Text(warning).font(.caption).fixedSize(horizontal:false,vertical:true)}}}
        }
        Button("Escolher outro arquivo") {preview=nil;review=nil;excluded=[];choices=[:];error=nil}.buttonStyle(ActionSurfaceStyle())
    }
    private func reviewGroup(_ group:ImportReviewGroup,items:[ImportReviewItem],plan:ImportReviewPlan)->some View {
        Card {
            Button {
                if expanded.contains(group) {expanded.remove(group)}else{expanded.insert(group)}
            } label: {
                HStack(spacing:12) {
                    Image(systemName:group.icon).foregroundStyle(group == .attention ? Theme.amber:Theme.blue)
                    Text(group.title).font(.headline);Spacer();Text("\(items.count)").font(.headline.monospacedDigit())
                    Image(systemName:expanded.contains(group) ? "chevron.up":"chevron.down").font(.caption.bold()).foregroundStyle(Theme.muted)
                }.frame(minHeight:44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("import-expand-"+group.rawValue).accessibilityValue(expanded.contains(group) ? "Expandido":"Recolhido")
            if expanded.contains(group) {
                if group == .updated || group == .new {
                    let allSelected=items.allSatisfy{!excluded.contains($0.id)}
                    Button(allSelected ? "Não importar este grupo":"Importar todo o grupo") {
                        if allSelected {excluded.formUnion(items.map(\.id))}else{excluded.subtract(items.map(\.id))}
                    }.buttonStyle(ActionSurfaceStyle()).accessibilityIdentifier("import-select-"+group.rawValue)
                }
                LazyVStack(alignment:.leading,spacing:18) {
                    ForEach(items) {item in
                        VStack(alignment:.leading,spacing:8) {
                            if group == .attention {
                                ImportReviewRow(item:item)
                                Button(choices[item.id]==nil ? "Conferir este caso":"Correspondência definida · alterar") {
                                    if let match=plan.matches.first(where:{$0.id==item.id}) {resolving=ImportResolutionItem(match:match)}
                                }.buttonStyle(ActionSurfaceStyle())
                            } else if group == .absent {ImportReviewRow(item:item)}
                            else {
                                Toggle(isOn:Binding(get:{!excluded.contains(item.id)},set:{if $0 {excluded.remove(item.id)}else{excluded.insert(item.id)}})) {ImportReviewRow(item:item)}.accessibilityIdentifier("import-item-"+item.id)
                            }
                            Divider()
                        }
                    }
                }.padding(.top,12)
            }
            if group == .absent {
                Text(plan.removalExplanation).font(.caption).foregroundStyle(Theme.muted)
                if items.contains(where:{!$0.joint}) {
                    Toggle("Remover ausentes desta conta",isOn:$removeAbsent).accessibilityIdentifier("import-remove-absent")
                    Text("Ative somente se o arquivo contém a posição completa da conta para os grupos comparados. Sem essa confirmação, os ausentes continuam no patrimônio. Você poderá desfazer pelo histórico de importações.").font(.caption).foregroundStyle(Theme.muted)
                }
            } else if group == .attention {Text("Estes itens ficam fora da importação até serem identificados. Você pode importar os demais sem revisar um por um.").font(.caption).foregroundStyle(Theme.amber)}
        }
    }
    private func confirmation(_ plan:ImportReviewPlan)->some View {
        let active=plan.matches.filter{!excluded.contains($0.id) && (!$0.needsChoice || choices[$0.id] != nil)}
        let joints=active.contains {match in let target=choices[match.id] ?? match.automaticID;return target.map{(plan.portfolio.family?.assignments["position:"+$0]?.count ?? 0)>1} ?? false}
        let skipped=plan.matches.count-active.count
        let removalCount=removeAbsent ? (plan.groups[.absent] ?? []).filter{!$0.joint}.count:0
        return VStack(alignment:.leading,spacing:10) {
            if joints {
                Toggle("O extrato informa o total dos bens conjuntos",isOn:$confirmJoint).font(.subheadline)
                Text("As participações serão preservadas. Não confirme se o arquivo traz apenas sua parcela.").font(.caption).foregroundStyle(Theme.muted)
            }
            HStack {Text(plan.preview.isPosition ? "\(active.count) posições · \(removalCount) remoções":"\(plan.preview.movements.count) eventos").font(.caption).accessibilityIdentifier("import-selection-count");Spacer();if plan.preview.isPosition {Text(FinancialFormat.money(active.compactMap{ $0.incoming.marketValue }.reduce(0,+))).font(.subheadline.bold())}}
            if active.contains(where:{$0.incoming.marketValue==nil}) {Text("Total parcial: há posições sem avaliação.").font(.caption).foregroundStyle(Theme.amber)}
            if skipped>0 {Text("\(skipped) item(ns) fora desta importação; os registros existentes serão preservados.").font(.caption).foregroundStyle(Theme.muted)}
            if let error {Text(error).font(.caption).foregroundStyle(Theme.amber)}
            PrimaryButton(title:saving ? "Salvando importação…":plan.alreadyImported ? "Concluir":"Confirmar importação",icon:"checkmark") {confirm(plan)}
                .disabled(saving || joints && !confirmJoint || (!plan.alreadyImported && active.isEmpty && plan.preview.movements.isEmpty && removalCount==0)).accessibilityIdentifier("import-confirm")
        }.padding(.horizontal,20).padding(.top,14).padding(.bottom,10).background(.regularMaterial).overlay(alignment:.top){Divider()}
    }
    @MainActor private func prepareReview() async {
        guard let preview else{review=nil;return}
        guard store.canonicalPortfolio.family==nil || ownerID != nil else{review=nil;preparing=false;return}
        preparing=true;review=nil;excluded=[];choices=[:];confirmJoint=false;removeAbsent=false
        let canonical=store.canonicalPortfolio,owner=ownerID,revision=store.portfolioRevision
        let prepared=await Task.detached(priority:.userInitiated) {ImportReviewEngine.prepare(preview,canonical:canonical,ownerID:owner)}.value
        guard !Task.isCancelled,revision==store.portfolioRevision,owner==ownerID else{return}
        review=prepared;reviewRevision=revision;preparing=false
    }
    private func confirm(_ plan:ImportReviewPlan) {
        if plan.alreadyImported {dismiss();return}
        saving=true;error=nil
        let excluded=excluded,choices=choices,remove=removeAbsent,joint=confirmJoint,revision=reviewRevision,owner=ownerID
        Task {
            defer{saving=false}
            do {
                let selection=try await Task.detached(priority:.userInitiated) {try plan.selection(excluded:excluded,choices:choices,removeAbsent:remove,confirmJoint:joint)}.value
                if await store.commitImport(selection,ownerID:owner,expectedRevision:revision) {dismiss()}
                else {error=store.errorMessage}
            }catch{self.error=error.localizedDescription}
        }
    }
    private func read(_ url: URL) {
        loading = true; error = nil
        Task {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() }; loading = false }
            do {
                let date=asOf,source=provider,symbol=ubsSymbol,market=ubsMarket,account=ubsAccount
                preview = try await Task.detached(priority: .userInitiated) {try BrokerImporter.read(url:url,provider:source,asOf:date,symbol:symbol,market:market,account:account)}.value
                excluded=[];choices=[:];confirmJoint=false;removeAbsent=false
            } catch { self.error = error.localizedDescription }
        }
    }
}
