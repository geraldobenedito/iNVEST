import SwiftUI
import CloudKit
import InvestCore

struct FamilyScopeBar:View {
    @Environment(InvestStore.self) private var store
    var body:some View {
        if let family=store.canonicalPortfolio.family {
            @Bindable var store=store
            HStack {
                Menu {
                    Button("Família") {store.familyScope = .family}
                    if let mine=store.myPersonID {Button("Minha visão") {store.familyScope = .person(mine)}}
                    ForEach(family.people.filter{!$0.inactive}) {person in Button(person.name) {store.familyScope = .person(person.id)}}
                } label: {Label(scopeName(family),systemImage:"person.2.fill").font(.subheadline.bold()).frame(minHeight:44)}
                Spacer()
                Text(store.familyService?.status ?? "Dados locais").font(.caption2).foregroundStyle(Theme.muted).lineLimit(2)
            }.padding(.horizontal,20).background(Theme.ice)
        }
    }
    private func scopeName(_ f:FamilyMetadata)->String {
        switch store.familyScope {case .family:return "Família";case .person(let id):return id==store.myPersonID ? "Minha visão":f.people.first{$0.id==id}?.name ?? "Integrante"}
    }
}
struct FamilyNewOwnerPicker:View {
    @Environment(InvestStore.self) private var store
    @Binding var ownerID:String
    var body:some View {
        if let family=store.canonicalPortfolio.family {
            Section("Titular do registro") {
                Picker("Titular",selection:$ownerID) {
                    Text("Escolha uma pessoa").tag("")
                    ForEach(family.people.filter{!$0.inactive}) {Text($0.name).tag($0.id)}
                }
                Text("O patrimônio e o histórico de custo serão atribuídos à pessoa escolhida.").font(.caption)
            }
        }
    }
}
struct FamilyOwnerCaption:View {
    @Environment(InvestStore.self) private var store
    let key:String
    var body:some View {
        if let family=store.canonicalPortfolio.family,let shares=family.assignments[key] {
            Text(shares.count>1 ? "Bem da família · adquirido em conjunto":"Bem individual").font(.caption2.bold())
            Text(shares.map{share in
                let name=family.people.first{$0.id==share.personID}?.name ?? "Integrante"
                return shares.count==1 ? "Titular: \(name)":"\(name) \(FinancialFormat.number(share.percent))%"
            }.joined(separator:" · ")).font(.caption2).foregroundStyle(Theme.muted)
        }
    }
}
struct FamilyEditNotice:View {
    @Environment(InvestStore.self) private var store
    let key:String
    var body:some View {
        if let family=store.canonicalPortfolio.family,let shares=family.assignments[key] {
            Section("Registro da família") {
                Text(shares.map{share in "\(family.people.first{$0.id==share.personID}?.name ?? "Integrante") · \(FinancialFormat.number(share.percent))%"}.joined(separator:" · "))
                if shares.count>1 {Text("Este registro é conjunto. Alterações no valor integral afetam as participações de todos; exclusões devem ser feitas na visão Família. Você pode revisar a divisão em Família → Titularidade.").font(.caption)}
            }
        }
    }
}
struct FamilySettingsView:View {
    @Environment(InvestStore.self) private var store
    @State private var checkingAccount=false
    @State private var familyName="Minha família"
    @State private var personName=""
    @State private var consent=false
    @State private var reviewed=false
    @State private var sharing:ShareRoute?
    @State private var action:FamilyAction?
    @State private var message:String?
    @State private var recoveryToRestore:IndividualRecovery?
    var body:some View {
        List {
            if let service=store.familyService,service.admissionPending {
                Section("Concluir entrada na família") {
                    FamilyPendingAdmissionContent(service:service)
                    if service.problem != nil, !service.diagnosticSummary.isEmpty {
                        DisclosureGroup("Detalhes para suporte") {
                            Text(service.diagnosticSummary).font(.caption.monospaced()).textSelection(.enabled)
                            ShareLink("Compartilhar diagnóstico", item: service.diagnosticSummary)
                        }
                    }
                }
            } else if let family=store.canonicalPortfolio.family,let service=store.familyService {
                Section(family.name) {
                    Label(service.status,systemImage:service.conflict == nil ? "icloud":"exclamationmark.icloud")
                    if let progress=service.uploadProgress {ProgressView();Text(progress).font(.caption).accessibilityIdentifier("family-upload-progress")}
                    if let date=service.lastSync {Text("Última sincronização: \(date.formatted())").font(.caption)}
                    if let date=service.privateRecoveryConfirmed() {Text("Cópia privada confirmada: \(date.formatted())").font(.caption)}
                    if let problem=service.recoveryProblem {Text("Os dados da família foram enviados. A cópia privada ainda precisa ser atualizada. \(problem)").font(.caption).foregroundStyle(Theme.amber)}
                    Button("Sincronizar agora") {Task{await service.synchronize()}}.disabled(service.isBusy || (service.retryNotBefore.map{$0>Date()} ?? false))
                    if let problem=service.problem {Text(problem).font(.caption).foregroundStyle(Theme.amber)}
                    if let retry=service.retryNotBefore,retry>Date() {Text("Nova tentativa automática a partir de \(retry.formatted(date:.omitted,time:.standard)). As alterações continuam salvas neste aparelho.").font(.caption).foregroundStyle(Theme.muted)}
                    if !service.diagnosticSummary.isEmpty,service.problem != nil {
                        DisclosureGroup("Detalhes para suporte") {
                            Text(service.diagnosticSummary).font(.caption.monospaced()).textSelection(.enabled).accessibilityIdentifier("family-sync-diagnostic")
                            ShareLink("Compartilhar diagnóstico",item:service.diagnosticSummary).accessibilityIdentifier("family-share-diagnostic")
                        }
                    }
                }
                if service.conflict != nil {
                    Section("Conflito — nenhuma versão será sobrescrita sem confirmação") {
                        ForEach(service.conflictKeys,id:\.self) {key in NavigationLink(key) {FamilyConflictView(key:key)}}
                        Button("Manter versão recebida") {service.resolveConflict(useLocal:false)}
                        Button("Aplicar minha versão após conferir",role:.destructive) {action = .localConflict}
                    }
                }
                Section("Integrantes · todos podem gerir as finanças") {
                    Text("Mantenham o iNVEST atualizado nos dois aparelhos. Uma versão antiga pode não conseguir ler importações mais recentes.").font(.caption).foregroundStyle(.secondary)
                    ForEach(family.people) {person in
                        NavigationLink {FamilyPersonEditor(person:person)} label: {
                            VStack(alignment:.leading) {Text(person.name);Text(person.inactive ? "Fora dos totais atuais":person.id==family.principalID ? "Responsável pelo compartilhamento":"Adulto · gestão financeira").font(.caption).foregroundStyle(.secondary)}
                        }
                        if service.session?.isOwner == true,person.id != family.principalID,!person.inactive {
                            Button("Remover \(person.name)",role:.destructive) {action = .remove(person)}
                        }
                    }
                    if service.session?.isOwner == true {
                        Button("Convidar ou gerenciar compartilhamento") {Task{do{sharing=ShareRoute(share:try await service.prepareShare())}catch{message=FamilyCloudErrorText.message(error)}}}.disabled(service.isBusy || (service.retryNotBefore.map{$0>Date()} ?? false))
                    }
                }
                if service.isFrozen {Section("Transferência") {NavigationLink("Continuar migração da família") {FamilyTransferView()}}}
                Section("Titularidade e participações") {
                    NavigationLink("Revisar titular de cada registro") {FamilyOwnershipList()}
                    Text("A conta principal administra acesso, não a propriedade dos investimentos. Valores conjuntos devem ter participações confirmadas.").font(.caption)
                }
                if service.hasPreviousOwnedShare {Section("Compartilhamento anterior") {
                    Text("Encerre a cópia anterior somente depois de todos aceitarem a nova família. A lista de participantes será conferida antes da exclusão.").font(.caption)
                    Button("Encerrar cópia anterior",role:.destructive) {action = .closePrevious}
                }}
                Section("Sua recuperação") {
                    Text("Na saída voluntária tentaremos atualizar sua cópia. Se você for removido antes de sincronizar, ficará disponível a última cópia individual salva, identificada pela data.").font(.caption)
                    if service.session?.isOwner == false {
                        Button("Sair da família",role:.destructive) {action = .leave}
                        if service.problem != nil {Button("Sair usando a última cópia disponível",role:.destructive) {action = .leaveLast}}
                    }
                    else {
                        NavigationLink("Transferir administração") {FamilyTransferView()}
                        Button("Encerrar família",role:.destructive) {action = .close}.disabled(service.isFrozen)
                        if service.isFrozen {Text("Conclua a migração e aceite o novo convite antes de encerrar o compartilhamento anterior.").font(.caption)}
                    }
                }
            } else {
                Section {
                    Image(systemName:"person.2.circle.fill").font(.system(size:48)).foregroundStyle(Theme.blue)
                    Text("Construam o futuro juntos.").font(.title2.bold())
                    Text("Até seis adultos, com visão individual e familiar. Cada pessoa usa sua própria conta iCloud. Não precisa pertencer ao Compartilhamento Familiar da Apple.")
                    Text("A autenticação usa automaticamente a conta conectada em Ajustes do iPhone → seu nome → iCloud. Não há login ‘Entrar com Apple’ dentro do iNVEST.").font(.caption)
                    Button(checkingAccount ? "Verificando conta…":"Verificar acesso ao iCloud") {
                        checkingAccount=true
                        Task {
                            defer{checkingAccount=false}
                            do {
                                guard let service=store.familyService else {message=store.familySetupError ?? "Não foi possível abrir o armazenamento local da família.";return}
                                _ = try await service.checkIdentity()
                                message="Sua conta iCloud está disponível para o iNVEST. Você pode continuar a criação da família."
                            } catch {message=FamilyCloudErrorText.message(error)}
                        }
                    }.disabled(checkingAccount || store.familyService?.isBusy == true)

                }
                Section("Criar uma família") {
                    TextField("Nome da família",text:$familyName)
                    TextField("Como você quer ser chamado",text:$personName)
                    Toggle("Conferi que os registros atuais são meus",isOn:$reviewed)
                    Toggle("Aceito enviar os registros ao iCloud e compartilhar a gestão financeira com os adultos convidados",isOn:$consent)
                    Button(store.familyService?.isBusy == true ? "Preparando família…":"Ativar família com iCloud") {
                        Task {await store.familyService?.create(name:familyName,personName:personName,portfolio:store.canonicalPortfolio)}
                    }.disabled(!consent || !reviewed || personName.trimmingCharacters(in:.whitespaces).isEmpty || familyName.trimmingCharacters(in:.whitespaces).isEmpty || store.isDemo || store.familyService?.isBusy == true || store.familyService == nil)
                    if store.isDemo {Text("Saia da demonstração para criar uma família real.").font(.caption)}
                }
                if let problem=store.familyService?.problem ?? store.familySetupError {Section("Não foi possível conectar") {Text(problem)}}
                Section("Recuperar meu espaço individual") {
                    Button("Buscar cópias privadas no iCloud") {Task{await store.familyService?.discoverRecoveries()}}
                    ForEach(Array((store.familyService?.pendingDrafts ?? []).enumerated()),id:\.offset) {_,copy in
                        Button("Rascunho local não enviado · \(copy.familyName) · \(copy.date.formatted())") {recoveryToRestore=copy}
                    }
                    ForEach(Array((store.familyService?.availableRecoveries ?? []).enumerated()),id:\.offset) {_,copy in
                        Button("Revisar cópia · \(copy.familyName) · \(copy.date.formatted())") {recoveryToRestore=copy}
                    }
                }
                Section("Já recebeu um convite?") {Text("Abra o link enviado pelo responsável. O sistema verifica sua conta iCloud e apresenta o convite no iNVEST.")}
            }
            Section("Privacidade e funcionamento") {
                Text("Os adultos convidados podem ver e editar todos os dados financeiros e as metas. O armazenamento compartilhado usa o espaço iCloud do responsável. Chaves da brapi ficam fora da família.").font(.caption)
                Text("Alterações offline ficam pendentes. A remoção de acesso só pode ser reconhecida por um aparelho offline quando ele se conectar. Exportações já realizadas não podem ser apagadas remotamente.").font(.caption)
            }
        }.navigationTitle("Família").sheet(item:$sharing) {route in FamilySharingController(share:route.share,onChanged:{Task{await store.familyService?.synchronize()}})}
        .confirmationDialog("Conferir alteração",isPresented:Binding(get:{action != nil},set:{if !$0{action=nil}}),titleVisibility:.visible) {
            Button("Confirmar",role:.destructive) {let selected=action;action=nil;Task{switch selected {
            case .leaveLast:await store.familyService?.leave(useLastCopy:true)
            case .leave:await store.familyService?.leave()
            case .closePrevious:await store.familyService?.closePreviousShare()
            case .close:await store.familyService?.closeFamily()
            case .remove(let p):await store.familyService?.removeParticipant(p.cloudUserID)
            case .localConflict:store.familyService?.resolveConflict(useLocal:true)
            case nil:break
            }}}
        } message:{Text(actionMessage)}
        .confirmationDialog("Restaurar sua última cópia individual?",isPresented:Binding(get:{recoveryToRestore != nil},set:{if !$0{recoveryToRestore=nil}}),titleVisibility:.visible) {
            Button("Restaurar cópia individual",role:.destructive) {if let copy=recoveryToRestore {store.restoreIndividualRecovery(copy)};recoveryToRestore=nil}
        } message:{Text("A carteira individual deste aparelho será substituída. A cópia não inclui as metas familiares e pode estar desatualizada. Faça um backup antes de continuar.")}
        .alert("Família",isPresented:Binding(get:{message != nil},set:{if !$0{message=nil}})) {Button("Entendi"){message=nil}} message:{Text(message ?? "")}
    }
    private var actionMessage:String {switch action {
    case .leaveLast:"Não será exigido o envio das alterações pendentes. Recuperaremos a última cópia individual disponível e preservaremos um rascunho local dos seus registros não enviados. A saída ainda precisa de conexão para revogar o acesso."
    case .leave:"Seu espaço individual será recuperado da última cópia disponível. Alterações pendentes serão conferidas antes da saída."
    case .closePrevious:"A zona anterior no seu iCloud será excluída após confirmar que todos os integrantes ativos aceitaram a nova família. O compartilhamento atual será preservado."
    case .close:"O compartilhamento será removido para todos. Cada integrante dependerá da própria última cópia sincronizada. Atualize os aparelhos antes de continuar."
    case .remove(let p):"\(p.name) perderá o acesso. Seus valores sairão dos totais atuais, sem transferir juridicamente propriedade ou dívida. A pessoa poderá recuperar a última cópia individual disponível."
    case .localConflict:"Sua versão substituirá os registros conflitantes que você conferiu. A operação terá autoria e nova revisão."
    case nil:""
    }}
}
private enum FamilyAction {case leave,leaveLast,close,closePrevious,remove(FamilyPerson),localConflict}
private struct ShareRoute:Identifiable {let id=UUID();let share:CKShare}
struct FamilySharingController:UIViewControllerRepresentable {
    let share:CKShare
    var onChanged:()->Void
    func makeCoordinator()->Coordinator {Coordinator(onChanged:onChanged)}
    func makeUIViewController(context:Context)->UICloudSharingController {
        let view=UICloudSharingController(share:share,container:CKContainer(identifier:CloudFamilyService.containerIdentifier))
        view.availablePermissions=[.allowPrivate,.allowReadWrite];view.delegate=context.coordinator;return view
    }
    func updateUIViewController(_ uiViewController:UICloudSharingController,context:Context) {}
    final class Coordinator:NSObject,UICloudSharingControllerDelegate {
        let onChanged:()->Void
        init(onChanged:@escaping()->Void){self.onChanged=onChanged}
        func itemTitle(for csc:UICloudSharingController)->String? {"Família iNVEST"}
        func cloudSharingController(_ csc:UICloudSharingController,failedToSaveShareWithError error:Error) {onChanged()}
        func cloudSharingControllerDidSaveShare(_ csc:UICloudSharingController){onChanged()}
        func cloudSharingControllerDidStopSharing(_ csc:UICloudSharingController){onChanged()}
    }
}
struct FamilyPersonEditor:View {
    @Environment(InvestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var person:FamilyPerson
    var body:some View {
        Form {
            TextField("Nome",text:$person.name)
            Toggle("Participa do plano familiar",isOn:$person.participatesInPlan)
            DatePicker("Nascimento",selection:Binding(get:{person.birthDate ?? Calendar.current.date(byAdding:.year,value:-35,to:Date())!},set:{person.birthDate=$0}),in:...Calendar.current.date(byAdding:.year,value:-18,to:Date())!,displayedComponents:.date)
            if person.birthDate==nil {Button("Confirmar nascimento exibido") {person.birthDate=Calendar.current.date(byAdding:.year,value:-35,to:Date())}}
            Stepper("Viver de renda aos \(person.targetAge) anos",value:$person.targetAge,in:18...100)
            Stepper("Planejar até \(person.finalAge) anos",value:$person.finalAge,in:19...120)
            MoneyField("Aporte mensal antes da realização",value:$person.monthlyContribution)
            MoneyField("Renda ativa destinada às despesas familiares",value:$person.householdSupport)
            Text("Não informe a mesma parcela como suporte às despesas e como aporte. O suporte ativo não conta como renda passiva.").font(.caption)
            Button("Guardar contribuição") {
                guard !person.name.isEmpty,person.monthlyContribution>=0,person.householdSupport>=0,person.targetAge<person.finalAge else{return}
                if store.update({p in if let i=p.family?.people.firstIndex(where:{$0.id==person.id}) {p.family?.people[i]=person}}) {dismiss()}
            }
        }.navigationTitle(person.name)
    }
}
struct FamilyOwnershipList:View {
    @Environment(InvestStore.self) private var store
    var body:some View {
        List {
            ForEach((try? FamilyLedger.entities(store.canonicalPortfolio).values.filter{FamilyLedger.ownedKinds.contains($0.kind)}.sorted{$0.id<$1.id}) ?? []) {record in
                NavigationLink {FamilyOwnershipEditor(record:record)} label:{VStack(alignment:.leading){Text(FamilyRecordLabel.title(record));Text(record.kind.rawValue).font(.caption).foregroundStyle(.secondary)}}
            }
        }.navigationTitle("Titularidade")
    }
}
struct FamilyOwnershipEditor:View {
    @Environment(InvestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let record:FamilyEntity
    @State private var percentages:[String:Decimal]=[:]
    @State private var message:String?
    private var singleOwner:Bool { [.movement,.costEvent,.imported,.order].contains(record.kind) }
    var body:some View {
        Form {
            Text(FamilyRecordLabel.title(record)).font(.headline)
            Text(singleOwner ? "Movimentações e histórico de custo mantêm o titular da custódia. Para corrigir um extrato, desfaça a importação e importe novamente com o titular correto. Alterar apenas uma linha separaria a custódia do histórico de custo.":"Marque as participações de um bem adquirido em conjunto. A soma precisa ser 100%. No imóvel, aplica-se à participação da família já declarada. Movimentações e recebimentos mantêm sua titularidade própria.").font(.caption)
            ForEach(store.canonicalPortfolio.family?.people ?? []) {person in
                HStack {Text(person.name);TextField("Participação (%)",value:Binding(get:{percentages[person.id] ?? 0},set:{percentages[person.id]=$0}),format:.number).keyboardType(.decimalPad)}
            }
            if let message {Text(message).foregroundStyle(.red)}
            Button("Confirmar participações") {
                let shares=percentages.filter{$0.value>0}.map{FamilyShare($0.key,$0.value)}
                guard shares.map(\.percent).reduce(0,+)==100,shares.allSatisfy({$0.percent<=100}),!singleOwner || shares.count==1 else {message="Confira a soma de 100% e o titular único quando aplicável.";return}
                if store.update({$0.family?.assignments[record.id]=shares}) {dismiss()}
            }.disabled(singleOwner)
        }.navigationTitle("Participações").onAppear{percentages=Dictionary(uniqueKeysWithValues:(store.canonicalPortfolio.family?.assignments[record.id] ?? []).map{($0.personID,$0.percent)})}
    }
}
enum FamilyRecordLabel {
    static func detail(_ record:FamilyEntity,people:[FamilyPerson])->String {
        let d=JSONDecoder()
        switch record.kind {
        case .person:if let p=try? d.decode(FamilyPerson.self,from:record.payload) {return "\(p.name)\nNascimento: \(p.birthDate?.formatted(date:.numeric,time:.omitted) ?? "Não informado")\nRenda aos \(p.targetAge) anos, horizonte até \(p.finalAge) anos\nAporte: \(FinancialFormat.money(p.monthlyContribution))\nSuporte ativo: \(FinancialFormat.money(p.householdSupport))\n\(p.inactive ? "Inativo":"Ativo") · \(p.participatesInPlan ? "Participa do plano":"Fora do plano")"}
        case .cash:if let p=try? d.decode(FamilyCash.self,from:record.payload) {return "\(people.first{$0.id==p.personID}?.name ?? "Integrante")\nCaixa: \(FinancialFormat.money(p.amount))\nConfirmado: \(p.confirmedAt.formatted())"}
        case .position:if let p=try? d.decode(Position.self,from:record.payload) {return "Quantidade: \(FinancialFormat.number(p.quantity,digits:6))\nAvaliação: \(p.marketValue.map(FinancialFormat.money) ?? "Não informada")\nBase: \(p.asOf.formatted(date:.numeric,time:.omitted))"}
        case .movement:if let p=try? d.decode(Movement.self,from:record.payload) {return "\(p.kind.title) · \(p.date.formatted(date:.numeric,time:.omitted))\nQuantidade: \(FinancialFormat.number(p.quantity,digits:6))\nValor: \(p.amount.map(FinancialFormat.money) ?? "Não informado")"}
        case .property:if let p=try? d.decode(PropertyAsset.self,from:record.payload) {return "\(p.name) · \(p.kind) · \(p.purpose)\nAvaliação integral: \(FinancialFormat.money(p.value))\nParticipação declarada: \(FinancialFormat.number(p.ownership))%\n\(p.asOf.formatted(date:.numeric,time:.omitted))"}
        case .liability:if let p=try? d.decode(Liability.self,from:record.payload) {return "\(p.name)\nSaldo devedor: \(FinancialFormat.money(p.balance))\n\(p.asOf.formatted(date:.numeric,time:.omitted))"}
        case .entry:if let p=try? d.decode(CashEntry.self,from:record.payload) {return "\(p.isExpense ? "Despesa":"Renda"): \(FinancialFormat.money(p.amount))\n\(p.date.formatted(date:.numeric,time:.omitted)) · \(p.received ? "Realizado":"Previsto")\n\(p.recurring ? "Recorrente":"Avulso")"}
        case .family:if let p=try? d.decode(FamilyMetadata.self,from:record.payload) {return p.name+"\n"+p.people.map{"\($0.name) · aporte \(FinancialFormat.money($0.monthlyContribution)) · renda aos \($0.targetAge) anos\nNascimento: \($0.birthDate?.formatted(date:.numeric,time:.omitted) ?? "Não informado") · \($0.inactive ? "Inativo":"Ativo")"}.joined(separator:"\n")}
        case .plan:if let p=try? d.decode(LifePlan.self,from:record.payload) {return "Meta mensal: \(FinancialFormat.money(p.monthlyGoal))\nRetorno real: \(p.realReturn)% · renda: \(p.realIncomeRate)%\nInflação: \(p.inflation)% · \(p.withdrawals ? "Com consumo do principal":"Preserva principal")\nDependentes: \(p.dependents.count) · hipóteses \(p.confirmed ? "confirmadas":"não confirmadas")"}
        case .ownership:if let shares=try? d.decode([FamilyShare].self,from:record.payload) {return shares.map{share in "\(people.first{$0.id==share.personID}?.name ?? "Integrante"): \(FinancialFormat.number(share.percent))%"}.joined(separator:"\n")}
        case .costEvent:if let p=try? d.decode(CostEvent.self,from:record.payload) {return "\(p.symbol) · \(p.kind.rawValue)\nQuantidade: \(FinancialFormat.number(p.quantity,digits:6))\nCusto: \(FinancialFormat.money(p.amount)) · despesas: \(FinancialFormat.money(p.fees))\n\(p.date.formatted(date:.numeric,time:.omitted))"}
        default:break
        }
        // Remaining payloads are displayed with their full values for a deliberate review.
        guard let object=try? JSONSerialization.jsonObject(with:record.payload),let data=try? JSONSerialization.data(withJSONObject:object,options:[.prettyPrinted,.sortedKeys,.fragmentsAllowed]) else{return "Registro atualizado"}
        return String(data:data,encoding:.utf8) ?? "Registro atualizado"
    }
    static func title(_ record:FamilyEntity)->String {
        let d=JSONDecoder()
        switch record.kind {
        case .person:return (try? d.decode(FamilyPerson.self,from:record.payload))?.name ?? "Integrante"
        case .cash:return "Caixa confirmado"
        case .position:return (try? d.decode(Position.self,from:record.payload)).map{$0.symbol+" · "+$0.institution} ?? record.id
        case .movement:return (try? d.decode(Movement.self,from:record.payload)).map{$0.symbol+" · "+$0.description} ?? record.id
        case .property:return (try? d.decode(PropertyAsset.self,from:record.payload))?.name ?? record.id
        case .liability:return (try? d.decode(Liability.self,from:record.payload))?.name ?? record.id
        case .entry:return (try? d.decode(CashEntry.self,from:record.payload))?.name ?? record.id
        case .imported:return (try? d.decode(ImportRecord.self,from:record.payload))?.name ?? record.id
        default:return record.kind.rawValue
        }
    }
}
struct FamilyConflictView:View {
    @Environment(InvestStore.self) private var store
    let key:String
    var body:some View {
        List {
            if let operation=store.familyService?.conflict,let change=operation.changes.first(where:{$0.key==key}) {
                Section("Sua versão") {Text(change.after.map(FamilyRecordLabel.title) ?? "Excluir registro");Text(change.after.map{FamilyRecordLabel.detail($0,people:store.canonicalPortfolio.family?.people ?? [])} ?? "Exclusão").font(.subheadline).textSelection(.enabled)}
                Section("Última versão recebida") {
                    let row=store.familyService?.remoteEntity(key)
                    Text(row.map(FamilyRecordLabel.title) ?? "Registro removido");Text(row.map{FamilyRecordLabel.detail($0,people:store.canonicalPortfolio.family?.people ?? [])} ?? "Exclusão").font(.subheadline).textSelection(.enabled)
                }
            }
        }.navigationTitle("Comparar versões")
    }
}

struct FamilyPendingAdmissionContent: View {
    let service: CloudFamilyService
    var compact = false

    var body: some View {
        Label("Sua entrada ainda não foi confirmada", systemImage: "icloud.and.arrow.up")
            .font(.headline).accessibilityIdentifier("family-admission-pending")
        if !compact {
            Text("Sua carteira individual foi preservada. Conclua a verificação para abrir a carteira compartilhada.")
                .font(.subheadline)
            if let problem = service.problem { Text(problem).font(.caption).foregroundStyle(Theme.amber) }
        }
        if let progress = service.admissionProgress {
            ProgressView(progress).font(.caption).accessibilityIdentifier("family-admission-progress")
        } else if service.waitingForRetry, let retry = service.retryNotBefore {
            Text("Nova tentativa automática a partir de \(retry.formatted(date: .omitted, time: .shortened)).")
                .font(.caption).foregroundStyle(Theme.muted)
        }
        if !service.isBusy {
            Button("Concluir entrada na família") { Task { await service.synchronize() } }
                .frame(minHeight: 44).disabled(service.waitingForRetry)
        }
    }
}
