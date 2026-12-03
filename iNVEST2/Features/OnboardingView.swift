import SwiftUI
import CloudKit
import InvestCore

struct OnboardingView:View {
    @Environment(InvestStore.self) private var store
    @State private var link=""
    @State private var resolving=false
    @State private var linkMessage:String?
    private let titles=["Boas-vindas","Sua família","Sobre você","Sua direção","Primeiros passos"]
    private var step:Int {min(4,max(0,store.onboarding.step))}
    private var canContinue:Bool {
        if store.reviewingTutorial || store.canonicalPortfolio.family != nil {return !resolving}
        if step==2,store.onboarding.wantsPlan {return store.onboarding.birthConfirmed && store.onboarding.birthDate<=Date()}
        if step==3,store.onboarding.wantsPlan {return store.onboarding.monthlyGoal>0 && store.onboarding.monthlyContribution>=0}
        return !resolving
    }
    var body:some View {
        @Bindable var store=store
        NavigationStack {
            VStack(spacing:0) {
                VStack(alignment:.leading,spacing:10) {
                    Image("BrandWordmark").resizable().scaledToFit().frame(width:130,height:42).accessibilityLabel("iNVEST")
                    Text("Etapa \(step+1) de 5 · \(titles[step])").font(.subheadline.bold())
                    ProgressView(value:Double(step+1),total:5).tint(Theme.blue)
                }.frame(maxWidth:.infinity,alignment:.leading).padding().background(Theme.background)
                Form {
                    if step==0 {
                        Section("O que você quer construir?") {
                            Text("Seu patrimônio hoje. Sua renda no futuro.").font(.title2.bold())
                            Text("O iNVEST organiza o que você tem, acompanha o que recebe e ajuda a planejar quando poderá viver de renda.")
                        }
                        Section("Você vai encontrar") {
                            tutorial("Início","Patrimônio líquido, distância da meta e próximos passos.","house")
                            tutorial("Patrimônio","Investimentos, imóveis, caixa e dívidas. Você confere os valores e suas datas.","chart.pie")
                            tutorial("Plano","Renda desejada, prazo, aportes e cenários. As projeções dependem das hipóteses que você confirmar.","target")
                            tutorial("Renda","Recebimentos e custos por ano e mês. Previsto fica separado de recebido.","banknote")
                            tutorial("Radar","Alocação, concentração, vencimentos e acesso ao mercado.","dot.radiowaves.left.and.right")
                        }
                    }
                    if step==1 {
                        Section("Você recebeu um convite de família?") {
                            if let service=store.familyService,service.admissionPending {
                                FamilyPendingAdmissionContent(service:service)
                            } else if store.canonicalPortfolio.family != nil {
                                Label("Você já está em uma família",systemImage:"checkmark.circle")
                                Text("As metas são da família. No app, você alterna entre o patrimônio individual e o conjunto.")
                            } else {
                                Toggle("Tenho um link de convite",isOn:$store.onboarding.hasFamilyLink)
                                if store.onboarding.hasFamilyLink {
                                    TextField("Cole o link de convite iCloud",text:$link).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                                    PasteButton(payloadType:String.self) {values in link=values.first ?? ""}.frame(minHeight:44)
                                    Button(resolving ? "Conferindo convite…":"Conferir convite") {resolveInvitation()}.disabled(resolving || link.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty).frame(minHeight:44)
                                    if let linkMessage {Text(linkMessage).font(.caption).foregroundStyle(Theme.amber)}
                                    Text("Você também pode abrir o link recebido em Mensagens, Mail ou WhatsApp. O iNVEST apresentará o convite para sua confirmação. Se preferir, continue e ative depois em Perfil → Família.").font(.caption)
                                }
                                Text("A família usa o iCloud de cada pessoa. Os adultos convidados podem ver e editar os dados compartilhados; as metas ficam conjuntas. O convite só será aceito após sua confirmação na próxima tela.").font(.caption)
                            }
                        }
                        Section("Se você ainda não tem convite") {Text("Comece individualmente. Depois, você pode criar uma família e convidar outro adulto em Perfil → Família.")}
                    }
                    if step==2 {
                        Section("Como podemos chamar você?") {TextField("Nome ou apelido (opcional)",text:$store.onboarding.name).textContentType(.nickname);Text("Não é necessário criar uma conta do iNVEST. Seu nome pode preencher a apresentação em um convite.").font(.caption)}
                        if !store.reviewingTutorial,store.canonicalPortfolio.family==nil {
                            Section("Vamos iniciar seu plano?") {
                                Toggle("Quero começar meu plano agora",isOn:$store.onboarding.wantsPlan)
                                if store.onboarding.wantsPlan {
                                    DatePicker("Data de nascimento",selection:$store.onboarding.birthDate,in:...Date(),displayedComponents:.date)
                                    Toggle("Conferi minha data de nascimento",isOn:$store.onboarding.birthConfirmed)
                                    Text("Sua idade ajuda a calcular o prazo até a renda desejada. Estas informações ficam no dispositivo no modo individual.").font(.caption)
                                } else {Text("Você poderá preencher tudo depois, na aba Plano.").font(.caption)}
                            }
                        }
                    }
                    if step==3 {
                        if !store.reviewingTutorial,store.canonicalPortfolio.family==nil,store.onboarding.wantsPlan {
                            Section("Qual é sua direção?") {
                                MoneyField("Renda mensal desejada",value:$store.onboarding.monthlyGoal)
                                Stepper("Quero viver de renda aos \(store.onboarding.targetAge) anos",value:$store.onboarding.targetAge,in:18...99)
                                MoneyField("Aporte mensal livre após despesas",value:$store.onboarding.monthlyContribution)
                                Text("Valores em poder de compra de hoje. Seus custos com dependentes e as hipóteses da projeção serão detalhados no wizard do Plano.").font(.caption)
                                Text("Sua idade atual: \(max(0,JourneyEngine.calendar.dateComponents([.year],from:store.onboarding.birthDate,to:Date()).year ?? 0)) anos. Uma data já alcançada será tratada como início imediato.").font(.caption)
                            }
                        } else {
                            Section("Como seu plano funciona") {Text("A meta de renda e o prazo orientam o capital necessário, os aportes e os próximos passos. Configure o plano para conhecer a distância até seu objetivo.");Text("No modo família, as metas são conjuntas e cada integrante tem suas datas e contribuições.")}
                        }
                        Section("Planejar com clareza") {Text("Nenhuma projeção garante renda futura. Confirme suas hipóteses na aba Plano antes de usar o cenário. O app não executa ordens nem apura impostos.").font(.caption)}
                    }
                    if step==4 {
                        Section("Traga seu patrimônio") {
                            tutorial("Posição da B3","Mostra o que você tem e os valores na data do extrato.","chart.pie")
                            tutorial("Movimentações da B3","Ajudam a identificar recebimentos, compras e vendas para o preço médio.","list.bullet.rectangle")
                            Text("Use Excel ou CSV da B3, Posição Detalhada da XP ou Holdings da UBS. Escolha a instituição e confira as correspondências antes de importar. O iNVEST não solicita sua senha da corretora.").font(.caption)
                            Text("Imóveis, aluguéis, dívidas e outros registros também podem ser cadastrados manualmente.").font(.caption)
                        }
                        Section("Pronto para começar") {
                            Text("Sua carteira é local no modo individual. O compartilhamento com a família é opcional e usa o iCloud.").font(.caption)
                            if store.onboarding.wantsPlan && !store.reviewingTutorial && store.canonicalPortfolio.family==nil {Text("Suas respostas iniciais serão salvas como plano sem hipóteses confirmadas. Complete o wizard na aba Plano para calcular.").font(.caption)}
                            Button("Importar meus investimentos") {_ = store.finishOnboarding(importNow:true)}.frame(minHeight:44)
                            Button("Quero começar a construir") {
                                if store.finishOnboarding() { store.initialReserve = true }
                            }.frame(minHeight: 44)
                            Button("Entrar no iNVEST") {_ = store.finishOnboarding()}.buttonStyle(.borderedProminent).frame(minHeight:44)
                            Text("Você pode rever esta introdução em Perfil → Rever introdução e primeiros passos.").font(.caption)
                        }
                    }
                }.id(step)
                HStack {
                    if step>0 {Button("Voltar") {store.onboarding.step=step-1}.frame(minWidth:70,minHeight:44)}
                    Spacer()
                    if step<4 {Button("Continuar") {store.onboarding.step=step+1}.buttonStyle(.borderedProminent).frame(minHeight:44).disabled(!canContinue)}
                }.padding().background(Theme.background)
            }.navigationTitle(store.reviewingTutorial ? "Conheça o iNVEST":"Bem-vindo ao iNVEST").navigationBarTitleDisplayMode(.inline)
.toolbar {if store.reviewingTutorial {ToolbarItem(placement:.cancellationAction) {Button("Fechar") {store.needsOnboarding=false;store.reviewingTutorial=false}}}}
            .onChange(of:store.onboarding) {_,_ in store.saveOnboardingDraft()}
            .onChange(of:link) {_,_ in linkMessage=nil}
            .onChange(of:store.onboarding.birthDate) {_,_ in store.onboarding.birthConfirmed=false}
            .alert("Não foi possível concluir",isPresented:Binding(get:{store.errorMessage != nil},set:{if !$0 {store.errorMessage=nil}})) {Button("Entendi") {store.errorMessage=nil}} message:{Text(store.errorMessage ?? "")}
        }.interactiveDismissDisabled(resolving)
    }
    private func tutorial(_ title:String,_ detail:String,_ icon:String)->some View {HStack(alignment:.top,spacing:14) {Image(systemName:icon).foregroundStyle(Theme.blue).frame(width:30);VStack(alignment:.leading,spacing:5) {Text(title).font(.headline);Text(detail).font(.subheadline).foregroundStyle(Theme.muted)}}.padding(.vertical,6)}
    private func resolveInvitation() {
        guard let url=FamilyInviteLink.parse(link) else {linkMessage="Use o link original de convite, começando com https://www.icloud.com/share/.";return}
        resolving=true;linkMessage=nil
        Task {
            defer{resolving=false}
            do {
                let metadata:CKShare.Metadata=try await withCheckedThrowingContinuation {continuation in
                    CKContainer(identifier:CloudFamilyService.containerIdentifier).fetchShareMetadata(with:url) {metadata,error in
                        if let error {continuation.resume(throwing:error)} else if let metadata {continuation.resume(returning:metadata)} else {continuation.resume(throwing:FamilyError.corruptOperation)}
                    }
                }
                guard metadata.containerIdentifier==CloudFamilyService.containerIdentifier else {linkMessage="Este convite pertence a outro aplicativo. Peça um convite do iNVEST.";return}
                FamilyInvitationRouter.shared.receive(metadata)
            } catch let error as CKError where [.unknownItem,.zoneNotFound].contains(error.code) {
                linkMessage="Este convite não está disponível. Confira o link completo ou peça um novo convite ao responsável."
            } catch let error as CKError where error.code == .permissionFailure {
                linkMessage="Sua conta iCloud não tem acesso a este convite. Confirme com o responsável qual conta foi convidada."
            } catch {linkMessage=FamilyCloudErrorText.message(error)}
        }
    }
}
