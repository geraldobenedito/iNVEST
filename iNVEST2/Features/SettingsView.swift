import SwiftUI
import UniformTypeIdentifiers
import InvestCore

struct SettingsView: View {
    @Environment(InvestStore.self) private var store
    @State private var showGoals = false
    @State private var showImport = false
    @State private var showRestore = false
    @State private var restoreURL: URL?
    @State private var exportURL: URL?
    @State private var token = ""
    @State private var reminder = false
    @State private var confirmRestore = false
    @State private var confirmClear = false
    private var versionLabel: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
        return "Versão \(version) · Build \(build)"
    }
    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image("BrandIcon").resizable().scaledToFit()
                        .frame(width: 68, height: 68).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        Image("BrandWordmark").resizable().scaledToFit().frame(width: 136, height: 44).accessibilityLabel("iNVEST")
                        Text("Patrimônio com direção").font(.caption).foregroundStyle(Theme.muted)
                        Text(versionLabel).font(.caption2).foregroundStyle(Theme.muted)
                    }
                }.padding(.vertical, 8)
                Button { showGoals = true } label: { Label("Metas de alocação e caixa", systemImage: "target") }
                Button { showImport = true } label: { Label("Importar investimentos", systemImage: "tray.and.arrow.down") }
            }
            AppAccessSettingsSection()
            Section {
                Toggle("Lembrar de consultar o Radar às 8h", isOn: $reminder)
                    .onChange(of: reminder) { _, enabled in
                        UserDefaults.standard.set(enabled, forKey: "dailyReminder")
                        if enabled { Task { await store.enableDailyReminder() } } else { store.disableDailyReminder() }
                    }
            } header: { Text("Acompanhamento diário") } footer: { Text("O lembrete convida a abrir o radar. Ele não representa uma pesquisa automática de notícias ou uma análise executada em segundo plano.") }
            Section {
                SecureField("Sua chave pessoal brapi", text: $token).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Guardar chave com segurança") { store.saveToken(token.trimmingCharacters(in: .whitespacesAndNewlines)) }
                Link("Conhecer os planos e obter acesso ↗", destination: URL(string: "https://brapi.dev")!)
            } header: { Text("Cotações e fundamentos") } footer: { Text("A chave fica no Chaves do iPhone. Nas consultas, os códigos dos ativos são enviados à brapi; o extrato, a quantidade e o patrimônio não são enviados.") }
            Section("Conheça o iNVEST") {Button("Rever introdução e primeiros passos") {store.reviewTutorial()}}
            Section("Assinatura") {
                NavigationLink { SubscriptionView() } label: { Label("iNVEST Anual", systemImage: "creditcard") }
            }
            Section("Família e iCloud") { NavigationLink("Família · convites e sincronização") {FamilySettingsView()} }
            Section("Seus dados") {
                Button { do { exportURL = try store.exportBackup() } catch { store.errorMessage = error.localizedDescription } } label: { Label(store.canonicalPortfolio.family == nil ? "Preparar backup da carteira":"Preparar meu backup individual", systemImage: "square.and.arrow.up") }
                if store.canonicalPortfolio.family != nil {
                    Button("Preparar arquivo completo da família") {do{exportURL=try store.exportBackup(allFamily:true)}catch{store.errorMessage=error.localizedDescription}}
                    Text("O backup individual pode ser restaurado fora da família. O arquivo familiar contém todos os registros para guarda e conferência; não substitui automaticamente uma família no iCloud.").font(.caption)
                }
                if let original=store.previousIndividualBackupURL {ShareLink(item:original) {Label("Exportar carteira anterior à família",systemImage:"clock.arrow.circlepath")}}
                if let exportURL { ShareLink(item: exportURL) { Label("Compartilhar backup", systemImage: "square.and.arrow.up") } }
                Button { showRestore = true } label: { Label("Restaurar backup", systemImage: "arrow.counterclockwise") }
                NavigationLink { ImportHistoryView() } label: { Label("Histórico de importações", systemImage: "clock.arrow.circlepath") }
                NavigationLink { MovementHistoryView() } label: { Label("Todas as movimentações", systemImage: "list.bullet.rectangle") }
                NavigationLink { IncomeView() } label: { Label("Proventos e rendimentos", systemImage: "calendar") }
                NavigationLink { PrivacyView() } label: { Label("Privacidade e metodologia", systemImage: "hand.raised") }
            }
            Section {
                if store.isDemo { Button("Voltar à minha carteira") { store.load() } }
                else { Button("Experimentar com dados fictícios") { store.showDemo() }.disabled(store.familyService?.session != nil) }
                if store.canonicalPortfolio.family==nil {Button("Apagar dados deste dispositivo", role: .destructive) { confirmClear = true }}
            } footer: { Text("Faça um backup antes de trocar de aparelho ou apagar o app. O arquivo exportado contém informações financeiras: compartilhe-o apenas com quem você escolher.") }
        }.scrollContentBackground(.hidden).background(Theme.background)
            .navigationTitle("Ajustes").navigationBarTitleDisplayMode(.inline)
            .onAppear { token = store.token; reminder = UserDefaults.standard.bool(forKey: "dailyReminder") }
            .sheet(isPresented: $showGoals) { GoalsEditor() }
            .sheet(isPresented: $showImport) { ImportView() }
            .fileImporter(isPresented: $showRestore, allowedContentTypes: [.json]) { result in
                switch result { case .success(let url): restoreURL = url; confirmRestore = true; case .failure(let error): store.errorMessage = error.localizedDescription }
            }
            .confirmationDialog("Substituir a carteira pelo backup?", isPresented: $confirmRestore, titleVisibility: .visible) {
                Button("Restaurar e substituir", role: .destructive) {
                    guard let url = restoreURL else { return }
                    let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
                    do { try store.restoreBackup(from: url) } catch { store.errorMessage = error.localizedDescription }
                }
            } message: { Text("As posições, os planos e o histórico atuais serão substituídos pelo conteúdo do arquivo.") }
            .confirmationDialog("Apagar a carteira deste dispositivo?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Apagar carteira", role: .destructive) { if store.update({ $0 = Portfolio(); $0.legacyMigrated = true }) {store.clearTutorialPersonalAnswers()} }
            } message: { Text("Esta ação remove os dados da versão 2.0. Backups que você exportou e o banco legado não serão alterados.") }
    }
}

struct ImportHistoryView: View {
    @State private var undoID: String?
    @State private var undoSummary = ""
    @Environment(InvestStore.self) private var store
    var body: some View {
        List {
            if store.portfolio.imports.isEmpty { Text("Nenhuma importação confirmada.").foregroundStyle(.secondary) }
            ForEach(store.portfolio.imports.reversed()) { record in
                VStack(alignment: .leading, spacing: 6) {
                    Text(record.name).font(.subheadline.bold())
                    if let batch=store.canonicalPortfolio.familyBatches?.last(where:{!$0.undone && ($0.id == record.id || $0.id == FamilyBatch.reprocessedID(record.id, version: record.parserVersion ?? 1))}),store.canonicalPortfolio.family != nil {
                        Button("Desfazer importação",role:.destructive) {
                            do {
                                let next=try FamilyUndo.preview(batch.id,in:store.canonicalPortfolio)
                                undoSummary="Esta reversão altera apenas os registros deste lote que continuam iguais. Patrimônio financeiro familiar: \(FinancialFormat.money(store.portfolio.total)) → \(FinancialFormat.money(FamilyLedger.projection(next,personID:nil).total)). Registros usados por outro lote serão preservados."
                                undoID=batch.id
                            }catch{store.errorMessage=error.localizedDescription}
                        }
                    } else if let change=store.portfolio.wealthState.journal.last(where: { $0.afterImportID == record.id && !$0.undone }) {
                        Button("Desfazer importação",role:.destructive) {
                            do {
                                let next=try ImportJournal.undo(change.id,in:store.portfolio)
                                undoSummary="Posições: \(store.portfolio.positions.count) → \(next.positions.count). Eventos: \(store.portfolio.movements.count) → \(next.movements.count). Patrimônio financeiro: \(FinancialFormat.money(store.portfolio.total)) → \(FinancialFormat.money(next.total)). Alterações independentes serão preservadas."
                                undoID=change.id
                            } catch { store.errorMessage=error.localizedDescription }
                        }
                    } else { Text("Registro anterior sem reversão individual disponível").font(.caption2).foregroundStyle(.secondary) }
                    Text("\(record.positions) posições · \(record.movements) novos eventos").font(.caption)
                    Text("Base \(record.asOf.formatted(date: .numeric, time: .omitted)) · importado \(record.importedAt.formatted(date: .numeric, time: .shortened))").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }.navigationTitle("Importações").confirmationDialog("Desfazer exatamente este lote?",isPresented:Binding(get:{undoID != nil},set:{if !$0 {undoID=nil}}),titleVisibility:.visible) {
            Button("Desfazer importação",role:.destructive) { if let id=undoID { _ = store.undoImport(id) };undoID=nil }
        } message: { Text(undoSummary) }
    }
}

struct MovementHistoryView: View {
    @Environment(InvestStore.self) private var store
    var body: some View {
        List {
            if store.portfolio.movements.isEmpty { Text("Importe um extrato de movimentação ou negociação.").foregroundStyle(.secondary) }
            ForEach(store.portfolio.movements.sorted { $0.date > $1.date }) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.symbol).font(.subheadline.bold())
                        Text(item.description).font(.caption)
                        Text("\(item.date.formatted(date: .numeric, time: .omitted)) · \(item.institution)").font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer(); Text(item.amount.map(FinancialFormat.money) ?? "Sem valor financeiro").font(.subheadline).moneyPrivacy(store.hideValues)
                }
            }
        }.navigationTitle("Movimentações")
    }
}

struct PrivacyView: View {
    var body: some View {
        List {
            Section("Dados sob seu controle") {
                Text("No modo individual, a carteira, os extratos importados e seus planos são armazenados no dispositivo. Não há cadastro de conta, publicidade ou rastreamento no iNVEST 2.0.")
                Text("Ao ativar Família, os registros são sincronizados pelo CloudKit e compartilhados com os adultos convidados. Todos podem ver e editar as finanças. Uma cópia individual é salva no iCloud privado de cada participante; ela depende da última sincronização bem-sucedida. Chaves de API e os arquivos B3 originais não integram esse compartilhamento.")
                Text("Os arquivos da carteira podem integrar o backup do iPhone conforme seus ajustes de iCloud. O compartilhamento de um backup depende de uma ação sua.")
            }
            Section("Assinatura e pagamentos") {
                Text("A App Store processa a assinatura e os pagamentos. O iNVEST consulta o status da compra pela Apple para liberar o acesso. Você pode consultar e exportar seus registros a qualquer momento.")
                Link("Política de privacidade do iNVEST", destination: SubscriptionView.privacyURL)
            }
            Section("Serviços externos") {
                Text("Os tickers consultados são enviados à brapi. Indicadores macroeconômicos são consultados no Banco Central, e câmbio e cripto na AwesomeAPI. Os indicadores públicos são atualizados ao abrir o aplicativo ou ao solicitar uma atualização. Os serviços recebem metadados normais de conexão, como endereço IP.")
                Link("Documentação e condições da AwesomeAPI ↗", destination: URL(string: "https://docs.awesomeapi.com.br/api-de-moedas")!)
                Link("Política e condições da brapi ↗", destination: URL(string: "https://brapi.dev")!)
                Text("A importação B3 é local. O aplicativo não pede a senha da B3. Uma conexão automática futura depende de autorização do investidor e integração homologada.")
            }
            Section("Como os números são calculados") {
                Text("Patrimônio avaliado é a soma dos valores das posições conhecidas. Uma posição sem avaliação permanece desconhecida, e o patrimônio passa a ser parcial.")
                Text("O custo de aquisição só é usado quando informado. O preço implícito no extrato não é tratado como custo fiscal. Proventos são recebimentos identificados na movimentação importada.")
                Text("Metas e sinais do Radar são ferramentas de acompanhamento configuradas pelo usuário. Desvios não são caixa livre, e planos não são operações executadas. A variação patrimonial entre extratos não é apresentada como rentabilidade.")
                Text("O iNVEST não apura impostos, não verifica garantias individuais e não envia ordens. O radar desta versão usa regras transparentes sobre os dados locais; não gera recomendações por inteligência artificial.")
            }
        }.navigationTitle("Privacidade e método").navigationBarTitleDisplayMode(.inline)
    }
}
