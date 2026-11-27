import SwiftUI
import InvestCore

struct FamilyTransferView:View {
    @Environment(InvestStore.self) private var store
    @State private var target=""
    @State private var confirm=false
    @State private var cancel=false
    var body:some View {
        Form {
            Section("Continuidade da família") {
                Text("O novo responsável passa a hospedar os dados no próprio iCloud. A família mantém seus registros, participações e metas.")
                Text("Durante a mudança, a carteira anterior fica pausada. O novo responsável conclui a cópia no próprio aparelho e envia novos convites. O compartilhamento anterior é mantido como referência, sem novas alterações financeiras.").font(.caption)
            }
            if let service=store.familyService {
                if service.isFrozen {
                    Section("Migração em andamento") {
                        Text(service.status)
                        if service.transferTarget==service.identity {
                            Button("Concluir no meu iCloud") {Task{await service.completeTransfer()}}.disabled(service.isBusy)
                        }
                        if service.session?.isOwner == true,service.migrationURL==nil {Button("Cancelar transferência e retomar edições",role:.destructive) {cancel=true}.disabled(service.isBusy)}
                        if let url=service.migrationURL {Link("Abrir convite da nova família",destination:url)}
                        Text("Todos precisam aceitar o novo convite para voltar a editar. Nenhuma participação econômica é alterada.").font(.caption)
                    }
                } else if service.session?.isOwner == true {
                    Section("Novo responsável") {
                        Picker("Integrante",selection:$target) {
                            Text("Selecione um adulto").tag("")
                            ForEach(store.canonicalPortfolio.family?.people.filter{!$0.inactive && $0.cloudUserID != service.identity} ?? []) {Text($0.name).tag($0.id)}
                        }
                        Button("Iniciar transferência") {confirm=true}.disabled(target.isEmpty || service.isBusy)
                        Text("O integrante precisa ter aceitado o compartilhamento atual. Sincronize os aparelhos antes de iniciar.").font(.caption)
                    }
                }
                if let problem=service.problem {Section("Atenção") {Text(problem)}}
            }
        }.navigationTitle("Transferir administração")
        .confirmationDialog("Cancelar a transferência?",isPresented:$cancel,titleVisibility:.visible) {
            Button("Cancelar transferência",role:.destructive) {Task{await store.familyService?.cancelTransfer()}}
        } message:{Text("O cancelamento só é possível antes de a nova família ser publicada. Os registros e as participações atuais serão preservados.")}
        .confirmationDialog("Pausar edições e iniciar a transferência?",isPresented:$confirm,titleVisibility:.visible) {
            Button("Iniciar transferência",role:.destructive) {Task{await store.familyService?.beginTransfer(to:target)}}
        } message:{Text("O adulto escolhido deverá concluir a mudança no próprio iCloud. Os demais receberão novos convites.")}
    }
}
