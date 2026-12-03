import SwiftUI
import CloudKit

struct FamilyInvitation:Identifiable {let id=UUID();let metadata:CKShare.Metadata}
@MainActor @Observable final class FamilyInvitationRouter {
    static let shared=FamilyInvitationRouter()
    var invitation:FamilyInvitation?
    var synchronize:(() async -> Void)?
    func receive(_ metadata:CKShare.Metadata) {
        guard metadata.containerIdentifier==CloudFamilyService.containerIdentifier else{return}
        if invitation?.metadata.share.recordID != metadata.share.recordID {invitation=FamilyInvitation(metadata:metadata)}
    }
}
@MainActor final class InvestFamilyAppDelegate:NSObject,UIApplicationDelegate {
    func application(_ application:UIApplication,configurationForConnecting connectingSceneSession:UISceneSession,options:UIScene.ConnectionOptions)->UISceneConfiguration {
        if let metadata=options.cloudKitShareMetadata {FamilyInvitationRouter.shared.receive(metadata)}
        let configuration=UISceneConfiguration(name:nil,sessionRole:connectingSceneSession.role)
        configuration.delegateClass=InvestFamilySceneDelegate.self
        return configuration
    }
    func application(_ application:UIApplication,didReceiveRemoteNotification userInfo:[AnyHashable:Any],fetchCompletionHandler completionHandler:@escaping(UIBackgroundFetchResult)->Void) {
        Task {await FamilyInvitationRouter.shared.synchronize?();completionHandler(.newData)}
    }
}
@MainActor final class InvestFamilySceneDelegate:NSObject,UIWindowSceneDelegate {
    private var privacyCovers: [UIView] = []

    func sceneWillResignActive(_ scene: UIScene) {
        guard AppAccessLock.shared.isEnabled, let windowScene = scene as? UIWindowScene else { return }
        // Cover presented sheets as well as the root view before the system takes a snapshot.
        for window in windowScene.windows where !window.isHidden {
            let cover = UIView(frame: window.bounds)
            cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            cover.backgroundColor = UIColor(Theme.background)
            window.addSubview(cover)
            privacyCovers.append(cover)
        }
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        AppAccessLock.shared.didEnterBackground()
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        removePrivacyCovers()
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        removePrivacyCovers()
    }

    private func removePrivacyCovers() {
        privacyCovers.forEach { $0.removeFromSuperview() }
        privacyCovers.removeAll()
    }

    func scene(_ scene:UIScene,willConnectTo session:UISceneSession,options connectionOptions:UIScene.ConnectionOptions) {
        if let metadata=connectionOptions.cloudKitShareMetadata {FamilyInvitationRouter.shared.receive(metadata)}
    }
    func windowScene(_ windowScene:UIWindowScene,userDidAcceptCloudKitShareWith cloudKitShareMetadata:CKShare.Metadata) {FamilyInvitationRouter.shared.receive(cloudKitShareMetadata)}
}
struct FamilyJoinView:View {
    @Environment(InvestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let invitation:FamilyInvitation
    @State private var name=""
    @State private var consent=false
    @State private var merge=false
    @State private var requestedJoin = false
    private var resuming:Bool {store.familyService?.admissionPending == true && store.familyService?.session?.rootID == invitation.metadata.hierarchicalRootRecordID}
    var body:some View {
        NavigationStack {
            Form {
                Section("Convite para a família") {
                    Text(invitation.metadata.share[CKShare.SystemFieldKey.title] as? String ?? "Família iNVEST").font(.title2.bold())
                    Text("Todos os adultos convidados poderão consultar e gerir os dados financeiros e as metas. Sua conta iCloud será verificada pelo sistema.")
                    Text("Confira se os dois aparelhos estão com o iNVEST atualizado antes de continuar.").font(.caption)
                    if resuming {
                        Label("Retomar entrada já autorizada",systemImage:"arrow.clockwise")
                        Text("Seu nome e a escolha de incorporar dados já foram salvos. A nova tentativa apenas conclui a verificação, sem incorporar os mesmos registros novamente.").font(.caption)
                    } else {
                        TextField("Como você quer ser chamado",text:$name)
                        Toggle("Entendi e aceito compartilhar a gestão financeira",isOn:$consent)
                        if store.canonicalPortfolio.family == nil {
                            Toggle("Incorporar meus investimentos e registros locais",isOn:$merge)
                            Text("Seu plano e dependentes locais não substituirão o plano familiar. O arquivo individual anterior será preservado para conferência.").font(.caption)
                        }
                    }
                    if let progress = store.familyService?.admissionProgress {
                        ProgressView(progress).font(.subheadline)
                    }
                    Button(resuming ? "Concluir entrada na família" : "Aceitar e conferir família") {
                        requestedJoin = true
                    }
                    .disabled(requestedJoin || (!resuming && (!consent || name.trimmingCharacters(in: .whitespaces).isEmpty))
                              || store.familyService?.isBusy == true || store.familyService?.waitingForRetry == true || store.familyService == nil)
                    if store.familyService?.admissionPending == true {
                        Text("O iCloud recebeu o convite, mas sua entrada ainda precisa ser confirmada. Você pode tentar novamente ou concluir depois em Família. Seus dados individuais permanecem preservados.").font(.caption)
                    }
                    if let error=store.familyService?.problem ?? store.familySetupError {Text(error).foregroundStyle(Theme.amber)}
                }
            }
            .onAppear { if name.isEmpty { name = store.onboarding.name } }
            .task(id: requestedJoin) {
                guard requestedJoin, let service = store.familyService else { return }
                let completed = await service.accept(invitation.metadata, personName: name,
                                                     localPortfolio: merge ? store.canonicalPortfolio : nil)
                guard !Task.isCancelled else { return }
                requestedJoin = false
                if completed { dismiss() }
            }
            .navigationTitle("Entrar na família")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Agora não") { dismiss() }
                }
            }
        }
    }
}
