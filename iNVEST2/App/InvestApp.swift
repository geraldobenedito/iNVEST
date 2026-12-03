import SwiftUI
import InvestCore

@main
struct InvestApp: App {
    @UIApplicationDelegateAdaptor(InvestFamilyAppDelegate.self) private var appDelegate
    @State private var invitations=FamilyInvitationRouter.shared
    @State private var store = InvestStore()
    @State private var access = AppAccessLock.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if access.isLocked {
                    AppLockedView()
                } else {
                    unlockedContent
                }
            }
            .environment(store).environment(store.subscription).environment(access)
            .tint(Theme.blue)
            .environment(\.locale, Locale(identifier: "pt_BR"))
            .preferredColorScheme(.light)
            .task { await store.subscription.refreshAccess() }
            .task { await store.subscription.observeTransactions() }
            .task { await store.subscription.observeStorefront() }
            .task { await store.subscription.observeSubscriptionStatus() }
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active {
                    Task { await access.unlock(automatically: true) }
                    Task { await store.subscription.refreshAccess() }
                }
            }
        }
    }

    private var unlockedContent: some View {
        Group {
            if store.subscription.hasAccess {
                if store.needsOnboarding { OnboardingView() }
                else { RootView() }
            } else {
                NavigationStack { SubscriptionView() }.id(store.subscriptionArchiveIdentity)
            }
        }
        .sheet(item: Binding(
            get: { !access.isLocked && store.subscription.hasAccess ? invitations.invitation : nil },
            set: { if !access.isLocked && store.subscription.hasAccess { invitations.invitation = $0 } }
        )) { FamilyJoinView(invitation: $0).environment(store) }
    }
}

enum AppTab: String, CaseIterable {case today,portfolio,lifePlan,income,radar}

struct RootView: View {
    @Environment(InvestStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var router = AppRouter()

    var body: some View {
        @Bindable var store = store
        VStack(spacing: 0) {
            if store.isDemo {
                HStack {
                    Label("Carteira de demonstração", systemImage: "sparkles").font(.caption.weight(.medium))
                    Spacer()
                    Button("Sair") { store.load() }.font(.caption.bold())
                }.padding(.horizontal, 18).padding(.vertical, 9).background(Theme.ice)
            }
            if store.familyService?.accountLocked == true {
                ContentUnavailableView("Confirme sua conta iCloud",systemImage:"person.crop.circle.badge.exclamationmark",description:Text(store.familyService?.problem ?? "Estamos verificando a identidade antes de abrir os dados da família."))
                Button("Verificar novamente") {Task{await store.familyService?.resume()}}
            } else if let error = store.loadError {
                ContentUnavailableView("Sua carteira foi preservada", systemImage: "externaldrive.badge.exclamationmark", description: Text(error))
                Button("Tentar abrir novamente") { store.load() }.buttonStyle(.borderedProminent).padding()
            } else {
                if let service=store.familyService,service.admissionPending {
                    VStack(alignment:.leading,spacing:8) {FamilyPendingAdmissionContent(service:service,compact:true)}.padding().background(Theme.ice)
                }
                FamilyScopeBar()
                TabView(selection: $router.tab) {
                    navigation(.today) { JourneyHomeView() }.tabItem {Label("Início",systemImage:"house")}.tag(AppTab.today)
                    navigation(.portfolio) { WealthHomeView() }.tabItem {Label("Patrimônio",systemImage:"chart.pie")}.tag(AppTab.portfolio)
                    navigation(.lifePlan) { LifePlanView() }.tabItem {Label("Plano",systemImage:"target")}.tag(AppTab.lifePlan)
                    navigation(.income) { IncomeView() }.tabItem {Label("Renda",systemImage:"banknote")}.tag(AppTab.income)
                    navigation(.radar) { RadarView(selection:$router.radarSection) }.tabItem {Label("Radar",systemImage:"dot.radiowaves.left.and.right")}.tag(AppTab.radar)
                }.environment(router)
                .sheet(isPresented:$router.showImport) {ImportView()}

            }
        }
        .disabled(store.familyService?.isChangingWorkspace == true)
        .overlay {if store.familyService?.isChangingWorkspace == true {ProgressView("Preparando espaço da família…").padding(24).background(.regularMaterial,in:RoundedRectangle(cornerRadius:20))}}
        .task {
            if store.initialImport { router.showImport = true; store.initialImport = false }
            if store.initialReserve { router.open(.retirementReserve, in: .lifePlan); store.initialReserve = false }
            store.scheduleJourney()
            await store.familyService?.resume()
            store.scheduleJourney()
            await store.refreshIndicators()
        }
        .onChange(of: store.retirementLocalFile) { _, _ in store.scheduleJourney() }
        .onChange(of:scenePhase) {_,phase in if phase == .active {store.scheduleJourney();Task{await store.familyService?.resume()}}}
        .alert("Não foi possível concluir", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
            Button("Entendi", role: .cancel) { store.errorMessage = nil }
        } message: { Text(store.errorMessage ?? "") }
    }
    private func navigation<Content:View>(_ tab:AppTab,@ViewBuilder content:()->Content)->some View {
        NavigationStack(path:Binding(get:{router.paths[tab] ?? []},set:{router.paths[tab]=$0})) {
            content().navigationDestination(for:JourneyRoute.self) {JourneyDestination(route:$0)}
                .toolbar {ToolbarItemGroup(placement:.topBarTrailing) {
                    Button {router.showImport=true} label:{Image(systemName:"tray.and.arrow.down")}.accessibilityLabel("Importar movimentação")
                    Button {router.open(.settings)} label:{Image(systemName:"person.crop.circle")}.accessibilityLabel("Perfil e ajustes")
                }}
        }
    }

}
