import SwiftUI
import Observation
import InvestCore
import Security
import UserNotifications

@MainActor @Observable
final class InvestStore {
    let subscription = SubscriptionStore()
    private(set) var canonicalPortfolio = Portfolio() {
        didSet {
            scopedPortfolio = nil
            portfolioRevision += 1
            scheduleJourney()
        }
    }
    private(set) var portfolioRevision=0
    private(set) var journey:JourneyDashboard?
    private let wealthHistoryStore = WealthHistoryStore()
    private var recordedWealth: (file: URL, result: WealthHistoryStore.Result)?
    var wealthHistory: WealthHistoryStore.Result? {
        guard let recordedWealth, recordedWealth.file == wealthHistoryFile else { return nil }
        return recordedWealth.result
    }
    var isLoadingWealthHistory: Bool {
        wealthHistory == nil && wealthHistoryFile != nil && loadError == nil
    }
    private(set) var wealthComposition: IncomeAssetBreakdown?
    private(set) var financialCalendar: FinancialCalendar?
    private(set) var incomeInsights: PortfolioIncomeInsights?
    private(set) var retirement = RetirementLocalState()
    private(set) var retirementReadError = false
    @ObservationIgnored private var loadedRetirementFile: URL?
    @ObservationIgnored private var retirementRevision = 0
    private var journeyTask:Task<Void,Never>?
    private(set) var strategicPlan: StrategicPlanReport?
    private(set) var isCalculatingStrategicPlan = false
    private var strategicPlanTask: Task<Void, Never>?
    @ObservationIgnored private var strategicPlanInput: StrategicPlanInput?
    private struct StrategicPlanInput: Equatable {
        var revision: Int
        var day: Date
        var retirementRevision: Int
    }
    private var journeyRevision=0
    @ObservationIgnored private var journeyInput: JourneyInput?
    private struct JourneyInput: Equatable {
        let revision: Int
        let scope: FamilyScope
        let day: Date
        let retirementRevision: Int
        let historyFile: URL?
    }
    func scheduleJourney() {
        loadRetirementWorkspace()
        let now = Date()
        let input = JourneyInput(revision: portfolioRevision, scope: familyScope,
                                 day: JourneyEngine.calendar.startOfDay(for: now), retirementRevision: retirementRevision,
                                 historyFile: wealthHistoryFile)
        scheduleStrategicPlan(now: now, day: input.day)
        guard journeyInput != input else { return }
        journeyInput = input
        journey=nil
        wealthComposition = nil
        financialCalendar = nil
        incomeInsights = nil
        journeyRevision += 1;let revision=journeyRevision
        journeyTask?.cancel()
        let source = canonicalPortfolio, scope = familyScope, settings = retirement.settings
        journeyTask = Task {
            guard !Task.isCancelled else { return }
            let worker = Task.detached(priority: .userInitiated) {
                let dashboard = JourneyEngine.dashboard(source, scope: scope, now: now, includeLegacyProjection: false)
                let breakdown = IncomeAssetBreakdownEngine.build(dashboard.passive.assets.filter { !$0.asset.isCash })
                let visible = JourneyEngine.scoped(source, scope)
                let calendar = RetirementIncomeEngine.calendar(portfolio: source, scope: scope, dashboard: dashboard, settings: settings)
                let reserves = Dictionary(grouping: settings.reserve, by: \.id).compactMapValues { values -> Decimal? in
                    guard values.count == 1, let row = values.first,
                          row.ownershipKey == StrategicPlanEngine.ownershipKey(source, assetID: row.id),
                          row.amount.isFinite, row.amount > 0 else { return nil }
                    return row.amount * PassiveIncomeEngine.weight(source, key: row.id, scope: scope)
                }
                return (dashboard, breakdown, calendar,
                        PortfolioIncomeInsights(visible, reserveByPosition: reserves, dashboard: dashboard))
            }
            let (snapshot, composition, calendar, insights) = await withTaskCancellationHandler {
                await worker.value
            } onCancel: { worker.cancel() }
            guard !Task.isCancelled, revision == journeyRevision else { return }
            journey = snapshot
            wealthComposition = composition
            financialCalendar = calendar
            incomeInsights = insights
            if let file = input.historyFile, file == wealthHistoryFile, loadError == nil {
                #if DEBUG
                let historyDate = isDemo && ProcessInfo.processInfo.arguments.contains("--wealth-history-previous-day")
                    ? JourneyEngine.calendar.date(byAdding: .day, value: -1, to: now) ?? now : now
                #else
                let historyDate = now
                #endif
                let result = await wealthHistoryStore.record(snapshot.wealth, at: historyDate, file: file)
                guard !Task.isCancelled, revision == journeyRevision, file == wealthHistoryFile else { return }
                recordedWealth = (file, result)
            }
        }
    }
    private func scheduleStrategicPlan(now: Date, day: Date) {
        let input = StrategicPlanInput(revision: portfolioRevision, day: day, retirementRevision: retirementRevision)
        guard strategicPlanInput != input else { return }
        strategicPlanInput = input
        strategicPlanTask?.cancel()
        strategicPlan = nil
        let portfolio = canonicalPortfolio
        isCalculatingStrategicPlan = portfolio.wealthState.plan?.confirmed == true
        guard isCalculatingStrategicPlan else { return }
        let settings = retirement.settings
        strategicPlanTask = Task { [weak self] in
            let result = await buildStrategicPlan(portfolio, now: now, retirement: settings)
            guard let self, !Task.isCancelled, strategicPlanInput == input else { return }
            strategicPlan = result
            isCalculatingStrategicPlan = false
        }
    }

    var familyScope: FamilyScope = .family {didSet {scheduleJourney()}}
    var familyService: CloudFamilyService?
    var familySetupError: String?
    var familyImportOwnerID: String?
    @ObservationIgnored private var scopedPortfolio: (revision: Int, scope: FamilyScope, value: Portfolio)?
    var portfolio: Portfolio {
        let source = canonicalPortfolio
        guard source.family != nil else { return source }
        let revision = portfolioRevision
        let scope = familyScope
        if let scopedPortfolio, scopedPortfolio.revision == revision, scopedPortfolio.scope == scope {
            return scopedPortfolio.value
        }
        let personID: String?
        switch scope {
        case .family: personID = nil
        case .person(let id): personID = id
        }
        let value = FamilyLedger.projection(source, personID: personID)
        scopedPortfolio = (revision, scope, value)
        return value
    }
    var isFamilyOverview:Bool {canonicalPortfolio.family != nil && familyScope == .family}
    var selectedPersonName:String? {if case .person(let id)=familyScope {return canonicalPortfolio.family?.people.first{$0.id==id}?.name};return nil}
    var incomeTitle:String {isFamilyOverview ? "Renda líquida familiar realizada":selectedPersonName.map{"Renda líquida de \($0)"} ?? "Minha renda líquida realizada"}
    var netWorthTitle:String {isFamilyOverview ? "Patrimônio líquido da família":selectedPersonName.map{"Patrimônio líquido de \($0)"} ?? "Meu patrimônio líquido"}
    var planningPortfolio: Portfolio { canonicalPortfolio }
    var myPersonID: String? { canonicalPortfolio.family?.people.first{$0.cloudUserID==familyService?.identity}?.id }
    var editingPersonID: String? { if case .person(let id)=familyScope {return id};return myPersonID }
    private(set) var isDemo = false
    var isRefreshing = false
    var errorMessage: String?
    var loadError: String?
    var marketQuotes: [MarketQuote] = []
    var macro: [MacroIndicator] = []
    var marketMessages: [String] = []
    var indicators: [IndicatorSeries] = []
    var indicatorFailures: [IndicatorID: String] = [:]
    var isRefreshingIndicators = false
    var lastIndicatorAttempt: Date?
    var hideValues = false
    var token: String = Keychain.read() ?? ""
    var onboarding=OnboardingState()
    var needsOnboarding=false
    var reviewingTutorial=false
    var initialImport=false
    var initialReserve=false
    private var onboardingFile:URL {directory.appendingPathComponent("onboarding-v1.json")}
    func saveOnboardingDraft() {
        do {try JSONEncoder().encode(onboarding).write(to:onboardingFile,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])}
        catch {errorMessage="Não foi possível salvar esta etapa. Tente novamente antes de fechar o app."}
    }
    func reviewTutorial() {reviewingTutorial=true;onboarding.step=0;needsOnboarding=true}
    @discardableResult func finishOnboarding(importNow:Bool=false)->Bool {
        if !reviewingTutorial,onboarding.wantsPlan,canonicalPortfolio.family==nil,canonicalPortfolio.wealthState.plan==nil {
            guard onboarding.birthConfirmed,onboarding.monthlyGoal>0,onboarding.monthlyContribution>=0 else{return false}
            var plan=LifePlan();plan.birthDate=onboarding.birthDate;plan.targetAge=onboarding.targetAge
            plan.monthlyGoal=onboarding.monthlyGoal;plan.monthlyContribution=onboarding.monthlyContribution;plan.confirmed=false
            guard update({$0.wealthState.plan=plan}) else{return false}
        }
        var next=onboarding;next.completed=true;next.step=0
        do {try JSONEncoder().encode(next).write(to:onboardingFile,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])}
        catch {errorMessage="Não foi possível concluir a introdução. Suas respostas foram preservadas.";return false}
        onboarding=next;needsOnboarding=false;reviewingTutorial=false;initialImport=importNow
        return true
    }
    func clearTutorialPersonalAnswers() {
        onboarding=OnboardingState();onboarding.completed=true
        saveOnboardingDraft()
    }
    private func prepareOnboarding() {
        let args=ProcessInfo.processInfo.arguments
        if args.contains("--reset-ui-data") {try? FileManager.default.removeItem(at:onboardingFile)}
        if FileManager.default.fileExists(atPath:onboardingFile.path) {
            do {onboarding=try JSONDecoder().decode(OnboardingState.self,from:Data(contentsOf:onboardingFile))}
            catch {errorMessage="Não foi possível recuperar as respostas da introdução. Sua carteira foi preservada.";return}
        }
        let p=canonicalPortfolio
        let customTargets=p.targets.count != AllocationTarget.balanced.count || p.targets.contains {target in target.percent != AllocationTarget.balanced.first{$0.assetClass==target.assetClass}?.percent}
        let hasHistory = !p.history.isEmpty || !p.wealthState.costEvents.isEmpty || !p.wealthState.journal.isEmpty || !p.watchlist.isEmpty || customTargets || p.journey != nil
        let hasData = hasHistory || !p.positions.isEmpty || !p.movements.isEmpty || !p.imports.isEmpty || !p.orders.isEmpty || p.family != nil || p.wealthState.plan != nil || !p.wealthState.properties.isEmpty || !p.wealthState.entries.isEmpty || !p.wealthState.liabilities.isEmpty || p.legacyMigrated || p.availableCash != nil || familyService?.session != nil
        needsOnboarding = !onboarding.completed && !hasData && loadError==nil && familySetupError==nil
        if args.contains("--ui-testing") && !args.contains("--test-onboarding") {needsOnboarding=false}
    }
    private let directory: URL
    private var file: URL { directory.appendingPathComponent("portfolio-v2.json") }

    var planLocalFile: URL? {
        let space: String
        if isDemo {
            space = "demo:" + (canonicalPortfolio.family?.id ?? "solo")
        } else if let service = familyService {
            guard !service.accountLocked, !service.admissionPending, !service.isChangingWorkspace else { return nil }
            if let family = canonicalPortfolio.family {
                guard let session = service.session, session.familyID == family.id,
                      service.identity == session.identity else { return nil }
                space = "family:" + session.workspace
            } else {
                guard service.session == nil else { return nil }
                space = "solo"
            }
        } else {
            guard canonicalPortfolio.family == nil else { return nil }
            space = "solo"
        }
        let key = FamilyCodec.hash(Data(space.utf8))
        return directory.appendingPathComponent("plan-local-v1", isDirectory: true)
            .appendingPathComponent(key + ".json")
    }

    var retirementLocalFile: URL? {
        guard let file = planLocalFile else { return nil }
        return file.deletingPathExtension().appendingPathExtension("retirement.json")
    }

    private var wealthHistoryFile: URL? {
        guard let workspace = planLocalFile else { return nil }
        let scope: String
        switch familyScope {
        case .family: scope = "group"
        case .person(let id): scope = FamilyCodec.hash(Data(id.utf8))
        }
        return workspace.deletingPathExtension().appendingPathExtension("wealth-\(scope).json")
    }

    private func loadRetirementWorkspace() {
        let file = retirementLocalFile
        guard file != loadedRetirementFile else { return }
        loadedRetirementFile = file
        retirementRevision += 1
        do {
            retirement = try RetirementLocalState.load(file)
            retirementReadError = false
        } catch {
            retirement = .init()
            retirementReadError = true
        }
    }

    @discardableResult func saveRetirement(_ workspace: URL?, _ edit: (inout RetirementLocalState) -> Void) -> Bool {
        guard let file = retirementLocalFile, file == workspace, subscription.hasAccess, loadError == nil else { return false }
        loadRetirementWorkspace()
        guard !retirementReadError else { return false }
        var next = retirement
        edit(&next)
        do {
            try next.save(file)
            let changedSettings = next.settings != retirement.settings
            retirement = next
            if changedSettings {
                retirementRevision += 1
                scheduleJourney()
            }
            return true
        } catch {
            return false
        }
    }

    init() {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        if ProcessInfo.processInfo.arguments.contains("--ui-testing") {
            directory = documents.appendingPathComponent(ProcessInfo.processInfo.arguments.contains("--test-onboarding") ? "OnboardingUITestData":"UITestData", isDirectory: true)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if ProcessInfo.processInfo.arguments.contains("--reset-ui-data") {
                try? FileManager.default.removeItem(at: directory.appendingPathComponent("portfolio-v2.json"))
                try? FileManager.default.removeItem(at: directory.appendingPathComponent("plan-local-v1"))
            }
        } else { directory = documents }
        load()
        do {
            let service=try CloudFamilyService(directory:directory)
            familyService=service
            FamilyInvitationRouter.shared.synchronize={ [weak service] in await service?.resume() }
            service.onPortfolio={ [weak self] portfolio in
                guard let self else{return}
                if let family=portfolio.family,self.canonicalPortfolio.family==nil,!self.isDemo {
                    do{try self.preserveIndividualOriginal(familyID:family.id)}catch{self.errorMessage="A carteira individual original continua no aparelho, mas não foi possível criar a cópia adicional. \(error.localizedDescription)"}
                }
                self.canonicalPortfolio=portfolio
            }
            service.onDetached={ [weak self] recovery in
                guard let self else{return}
                let previousFamilyID=self.canonicalPortfolio.family?.id
                // Shared records leave the screen even if persisting the personal copy fails.
                self.canonicalPortfolio=recovery?.portfolio ?? Portfolio();self.familyScope = .family
                do {
                    if let recovery {
                        if let previousFamilyID {try self.preserveIndividualOriginal(familyID:previousFamilyID)}
                        try self.write(recovery.portfolio)
                    }else {self.load()}
                } catch {self.errorMessage="Sua cópia individual está disponível nesta sessão. Não foi possível salvar o arquivo local; exporte um backup antes de fechar o app. \(error.localizedDescription)"}
            }
        } catch { familySetupError="Não foi possível abrir o armazenamento da família. Sua carteira individual foi preservada." }
        restoreIndicatorCache()
        if ProcessInfo.processInfo.arguments.contains("--demo") { showDemo() }
        prepareOnboarding()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-testing"),ProcessInfo.processInfo.arguments.contains("--family-admission-demo") {familyService?.installUITestPendingAdmission()}
        if ProcessInfo.processInfo.arguments.contains("--ui-testing"),ProcessInfo.processInfo.arguments.contains("--family-upload-demo") {
            try? familyService?.installUITestChunkUpload(ongoing:ProcessInfo.processInfo.arguments.contains("--family-upload-ongoing"),throttled:ProcessInfo.processInfo.arguments.contains("--family-upload-throttled"))
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-testing"),ProcessInfo.processInfo.arguments.contains("--import-review-demo") {
            canonicalPortfolio=ImportReviewFixture.portfolio(family:ProcessInfo.processInfo.arguments.contains("--family-demo"));isDemo=true
            if canonicalPortfolio.family != nil {try? familyService?.installUITestFamily(canonicalPortfolio)}
        }
        #endif
    }
    func load() {
        isDemo = false; loadError = nil
        do {
            if FileManager.default.fileExists(atPath: file.path) {
                var decoded = try JSONDecoder().decode(Portfolio.self, from: Data(contentsOf: file))
                guard [2, 3, 4, 5].contains(decoded.schemaVersion) else { throw ImportFailure.invalidFile }
                if decoded.schemaVersion < 5 {
                    try Data(contentsOf: file).write(to: directory.appendingPathComponent("portfolio-before-schema5.json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                    decoded.schemaVersion = 5
                    let previous=decoded
                    JourneyProjectionEngine.recordBaselineIfNeeded(before:previous,after:&decoded)
                    try write(decoded)
                }
                try decoded.journeyState.validate(family:decoded.family)
                canonicalPortfolio = decoded
            } else {
                var initial = Portfolio()
                let legacy = directory.appendingPathComponent("invest.db")
                if FileManager.default.fileExists(atPath: legacy.path) {
                    initial.positions = try LegacyMigration.read(databaseURL: legacy)
                    initial.legacyMigrated = true
                }
                try write(initial); canonicalPortfolio = initial
            }
        } catch { loadError = "Não foi possível abrir sua carteira. O arquivo original foi preservado. \(error.localizedDescription)" }
    }
    private nonisolated static func encodeLocalPortfolio(_ next: Portfolio) throws -> Data {
        let data = try JSONEncoder().encode(next)
        guard data.count < 100_000_000 else { throw ImportFailure.tooLarge }
        return data
    }
    private func write(_ next: Portfolio) throws {
        let data = try Self.encodeLocalPortfolio(next)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    @discardableResult func update(ownerID:String? = nil, wholePositions: Bool = false, _ mutate: (inout Portfolio) throws -> Void) -> Bool {
        guard loadError == nil else { errorMessage = loadError; return false }
        guard subscription.hasAccess else { errorMessage = "Uma assinatura ativa libera alterações na carteira."; return false }
        do {
            if familyService?.accountLocked == true { throw FamilyError.invalidIdentity }
            let scope=wholePositions ? .family : (ownerID.map{FamilyScope.person($0)} ?? familyScope)
            let visible=wholePositions ? canonicalPortfolio : (ownerID.map{FamilyLedger.projection(canonicalPortfolio,personID:$0)} ?? portfolio)
            var next=visible;try mutate(&next)
            try next.journeyState.validate(family:next.family)
            if canonicalPortfolio.family != nil {
                guard let personID=ownerID ?? editingPersonID,let service=familyService else {throw FamilyError.missingOwner}
                next=try FamilyImport.merging(before:visible,after:next,canonical:canonicalPortfolio,personID:personID,scope:scope)
                JourneyProjectionEngine.recordBaselineIfNeeded(before:canonicalPortfolio,after:&next)
                try service.enqueue(before:canonicalPortfolio,after:next,label:"Alterar registros financeiros")
            } else {
                JourneyProjectionEngine.recordBaselineIfNeeded(before:canonicalPortfolio,after:&next)
                if !isDemo {try write(next)}
            }
            canonicalPortfolio=next
            return true
        } catch { errorMessage = error.localizedDescription; return false }
    }
    func upsert(_ position: Position,ownerID:String? = nil) -> Bool {
        update(ownerID:ownerID) { next in
            if let index = next.positions.firstIndex(where: { $0.id == position.id }) { next.positions[index] = position }
            else { next.positions.append(position) }
        }
    }
    func commit(_ preview: ImportPreview) -> Bool {
        guard subscription.hasAccess else { return false }
        if canonicalPortfolio.family != nil {
            do {
                guard let owner=familyImportOwnerID,let service=familyService,!service.accountLocked else{throw FamilyError.missingOwner}
                let next=try FamilyImport.apply(preview,to:canonicalPortfolio,personID:owner)
                try service.enqueue(before:canonicalPortfolio,after:next,label:"Importar \(preview.provider.title) · titular confirmado")
                canonicalPortfolio=next;return true
            }catch{errorMessage=error.localizedDescription;return false}
        }
        return update { $0 = try ImportJournal.apply(preview, to: $0) }
    }
    /// Prepare ledger changes off the UI actor; refuse to overwrite a newer sync or edit.
    func commitImport(_ preview:ImportPreview,ownerID:String?,expectedRevision:Int) async -> Bool {
        guard subscription.hasAccess, loadError==nil,portfolioRevision==expectedRevision else{errorMessage="A carteira mudou durante a revisão. Confira os grupos atualizados e tente novamente.";return false}
        let before=canonicalPortfolio,revision=portfolioRevision
        do {
            guard familyService?.accountLocked != true else{throw FamilyError.invalidIdentity}
            let prepared=try await Task.detached(priority:.userInitiated) {
                var next:Portfolio
                if before.family != nil {guard let ownerID else{throw FamilyError.missingOwner};next=try FamilyImport.apply(preview,to:before,personID:ownerID)}
                else {next=try ImportJournal.apply(preview,to:before);JourneyProjectionEngine.recordBaselineIfNeeded(before:before,after:&next)}
                try next.journeyState.validate(family:next.family)
                let data = try Self.encodeLocalPortfolio(next)
                return (next,data)
            }.value
            guard subscription.hasAccess, portfolioRevision==revision,familyService?.accountLocked != true else{errorMessage="A carteira foi atualizada enquanto a importação era preparada. Confira a nova revisão antes de confirmar.";return false}
            if before.family != nil {
                guard let service=familyService else{throw FamilyError.invalidIdentity}
                try service.enqueue(before:before,after:prepared.0,label:"Importar \(preview.provider.title) · revisão em grupos")
            } else if !isDemo {try prepared.1.write(to:file,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])}
            canonicalPortfolio=prepared.0;return true
        }catch{errorMessage=error.localizedDescription;return false}
    }
    func undoImport(_ id:String)->Bool {
        guard subscription.hasAccess else { return false }
        guard canonicalPortfolio.family != nil else{return update{$0=try ImportJournal.undo(id,in:$0)}}
        do {
            guard let service=familyService else{throw FamilyError.invalidIdentity}
            let next=try FamilyUndo.preview(id,in:canonicalPortfolio)
            try service.enqueue(before:canonicalPortfolio,after:next,label:"Desfazer importação revisada")
            canonicalPortfolio=next;return true
        }catch{errorMessage=error.localizedDescription;return false}
    }
    func restoreIndividualRecovery(_ recovery:IndividualRecovery) {
        guard familyService?.session==nil else{return}
        do {try write(recovery.portfolio);canonicalPortfolio=recovery.portfolio;isDemo=false}catch{errorMessage=error.localizedDescription}
    }
    func showDemo() {
        guard familyService?.session == nil else {errorMessage="Saia da família antes de abrir outra carteira.";return}
        isDemo = true; loadError = nil; canonicalPortfolio = DemoPortfolio.make()
        var wealth=WealthState()
        var home=PropertyAsset();home.name="Apartamento Exemplo";home.value=500000;wealth.properties=[home]
        var debt=Liability();debt.name="Financiamento Exemplo";debt.balance=200000;debt.propertyID=home.id;wealth.liabilities=[debt]
        var rent=CashEntry();rent.name="Aluguel Exemplo";rent.amount=2500;rent.recurring=true;rent.received=true;rent.propertyID=home.id
        var cost=CashEntry();cost.name="Condomínio Exemplo";cost.amount=400;cost.isExpense=true;cost.recurring=true;cost.received=true;cost.propertyID=home.id
        wealth.entries=[rent,cost]
        var plan=LifePlan();plan.confirmed=false
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-testing"),
           ProcessInfo.processInfo.arguments.contains("--income-lease-history-demo") {
            wealth.properties[0].rentalAmount = 3000
            wealth.properties[0].leaseStart = JourneyEngine.calendar.date(byAdding: .month, value: -2, to: Date())
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-testing"),
           ProcessInfo.processInfo.arguments.contains("--income-only-rent-demo") {
            canonicalPortfolio.movements = []
            wealth.entries = [rent]
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-testing"),ProcessInfo.processInfo.arguments.contains("--plan-demo") {plan.confirmed=true;canonicalPortfolio.availableCash=0;canonicalPortfolio.cashConfirmedAt=Date()}
        if ProcessInfo.processInfo.arguments.contains("--ui-testing"),
           ProcessInfo.processInfo.arguments.contains("--plan-insight-demo") {
            plan.confirmed = true
            plan.monthlyGoal = 25000
            var rent = BudgetItem()
            rent.name = "Aluguel ou prestação da moradia"
            rent.monthlyCost = 3500
            var travel = BudgetItem()
            travel.name = "Viagens e férias"
            travel.annualAmount = 12000
            travel.monthlyCost = 1000
            plan.budget = [rent, travel]
            var school = BudgetItem()
            school.name = "Escola, faculdade e cursos"
            school.monthlyCost = 2000
            var dependent = Dependent()
            dependent.name = "Clara"
            dependent.birthDate = JourneyEngine.calendar.date(byAdding: .year, value: -8, to: Date())!
            dependent.birthDateConfirmed = true
            dependent.budget = [school]
            plan.dependents = [dependent]
        }
        #endif
        wealth.plan=plan;canonicalPortfolio.wealthState=wealth
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-testing"),
           ProcessInfo.processInfo.arguments.contains("--contribution-reference-demo") {
            let calendar = JourneyEngine.calendar
            let now = Date()
            func movement(_ id: String, daysAgo: Int, kind: MovementKind = .transfer,
                          description: String) -> Movement {
                Movement(id: id, date: calendar.date(byAdding: .day, value: -daysAgo, to: now)!,
                         symbol: "CAIXA", institution: "Banco Aurora", kind: kind, description: description,
                         quantity: 1, amount: 1_250)
            }
            canonicalPortfolio.movements = [
                movement("old", daysAgo: 110, description: "Conciliação de reserva anterior"),
                movement("new", daysAgo: 3, description: "Conciliação de reserva recente"),
                movement("excluded", daysAgo: 1, kind: .buy, description: "Conciliação de reserva · compra")
            ] + (0..<105).map { movement("reference-other-\($0)", daysAgo: 15 + $0, description: "Transferência") }
                + [movement("archive", daysAgo: 150, description: "Conciliação de reserva arquivada")]
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-testing"),
           ProcessInfo.processInfo.arguments.contains("--simulator-payment-history") {
            let previousMonth = JourneyEngine.calendar.date(byAdding: .month, value: -1, to: JourneyEngine.monthStart(Date()))!
            canonicalPortfolio.movements.append(.init(date: previousMonth, symbol: "AÇÃO EXEMPLO", institution: "Corretora Exemplo",
                                                     kind: .income, description: "Dividendo de teste", quantity: 600, amount: 2_280))
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-testing"),ProcessInfo.processInfo.arguments.contains("--income-types-demo") {
            let previous=Calendar.current.date(byAdding:.month,value:-1,to:Date())!
            for (symbol,amount) in [("FII EXEMPLO",Decimal(2400)),("AÇÃO EXEMPLO",Decimal(1200))] {
                canonicalPortfolio.movements.append(.init(date:previous,symbol:symbol,institution:"Corretora Exemplo",kind:.income,description:"Distribuição fictícia",quantity:1,amount:amount))
            }
            canonicalPortfolio.positions.append(.init(id:"ui-coupon",symbol:"NTN-F EXEMPLO",name:"Tesouro com Juros Semestrais",institution:"Corretora Exemplo",assetClass:.fixedIncome,quantity:1,marketValue:50000,asOf:Date(),source:"Demonstração"))
            canonicalPortfolio.movements.append(.init(date:previous,symbol:"NTN-F EXEMPLO",institution:"Corretora Exemplo",kind:.income,description:"Juros semestrais fictícios",quantity:1,amount:1200))
        }
        #endif
        marketQuotes = []; macro = []; marketMessages = []
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-testing"),ProcessInfo.processInfo.arguments.contains("--family-demo") {
            var owner=FamilyPerson(id:"ui-owner",name:"Ana",cloudUserID:"ui-family-owner")
            owner.birthDate=Calendar.current.date(byAdding:.year,value:-40,to:Date());owner.monthlyContribution=1500
            var guest=FamilyPerson(id:"ui-guest",name:"Bruno",cloudUserID:"ui-family-guest")
            guest.birthDate=Calendar.current.date(byAdding:.year,value:-35,to:Date());guest.monthlyContribution=2500
            canonicalPortfolio.family=FamilyMetadata(id:"ui-family",name:"Família de exemplo",principal:owner)
            canonicalPortfolio.family?.people.append(guest)
            if ProcessInfo.processInfo.arguments.contains("--complete-plan-review-demo") {
                let now = Date()
                canonicalPortfolio.familyCash = [
                    .init(personID: owner.id, amount: 0, confirmedAt: now),
                    .init(personID: guest.id, amount: 0, confirmedAt: now)
                ]
                if let bond = canonicalPortfolio.positions.firstIndex(where: { $0.symbol == "TESOURO IPCA+" }) {
                    canonicalPortfolio.positions[bond].maturity = JourneyEngine.calendar.date(byAdding: .year, value: 5, to: now)
                }
            }
            do {
                try FamilyLedger.assignUnowned(&canonicalPortfolio,to:owner.id)
                if !ProcessInfo.processInfo.arguments.contains("--empty-family-guest"),let id=canonicalPortfolio.positions.last?.id {canonicalPortfolio.family?.assignments["position:"+id]=[.init(guest.id,100)]}
                if ProcessInfo.processInfo.arguments.contains("--income-types-demo") {
                    canonicalPortfolio.family?.assignments["property:"+home.id.uuidString]=[.init(owner.id,60),.init(guest.id,40)]
                    canonicalPortfolio.family?.assignments["entry:"+rent.id.uuidString]=[.init(owner.id,60),.init(guest.id,40)]
                    canonicalPortfolio.family?.assignments["entry:"+cost.id.uuidString]=[.init(owner.id,60),.init(guest.id,40)]
                }
                try familyService?.installUITestFamily(canonicalPortfolio)
            }catch{errorMessage=error.localizedDescription}
        }
        #endif
    }
    private func preserveIndividualOriginal(familyID:String) throws {
        guard FileManager.default.fileExists(atPath:file.path) else{return}
        let safeID=String(FamilyCodec.hash(Data(familyID.utf8)).prefix(20))
        let backup=directory.appendingPathComponent("portfolio-before-family-"+safeID+".json")
        guard !FileManager.default.fileExists(atPath:backup.path) else{return}
        try Data(contentsOf:file).write(to:backup,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
    }
    var previousIndividualBackupURL:URL? {
        let files=(try? FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:[.contentModificationDateKey])) ?? []
        return files.filter{$0.lastPathComponent.hasPrefix("portfolio-before-family-") && $0.pathExtension=="json"}.max {
            ((try? $0.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast)<((try? $1.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
        }
    }
    var canReadSubscriptionArchive: Bool { subscriptionArchiveIdentity != nil }

    var subscriptionArchiveIdentity: String? {
        guard loadError == nil else { return nil }
        guard let family = canonicalPortfolio.family else {
            return familyService?.accountLocked == true ? nil : "individual"
        }
        guard let service = familyService, let session = service.session,
              session.familyID == family.id, service.identity == session.identity,
              !service.accountLocked, !service.admissionPending, !service.isChangingWorkspace,
              family.people.contains(where: { !$0.inactive && $0.cloudUserID == session.identity }) else { return nil }
        return session.workspace
    }

    func exportBackup(allFamily:Bool=false) throws -> URL {
        guard canReadSubscriptionArchive else { throw FamilyError.invalidIdentity }
        let filename=allFamily ? "iNVEST-arquivo-familiar.json":canonicalPortfolio.family != nil ? "iNVEST-backup-individual.json":isDemo ? "iNVEST-demonstracao.json":"iNVEST-backup.json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let exported:Portfolio
        if canonicalPortfolio.family != nil {
            if allFamily {exported=canonicalPortfolio}
            else {guard let id=myPersonID else{throw FamilyError.invalidIdentity};exported=FamilyLedger.recovery(canonicalPortfolio,personID:id)}
        }else{exported=portfolio}
        try encoder.encode(exported).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return url
    }
    func restoreBackup(from url: URL) throws {
        guard canonicalPortfolio.family == nil else { throw FamilyError.conflict(["Restaure primeiro em modo individual; não substitua os dados de toda a família por um backup."]) }
        let data = try Data(contentsOf: url)
        guard data.count < 100_000_000 else { throw ImportFailure.tooLarge }
        let next = try JSONDecoder().decode(Portfolio.self, from: data)
        guard next.family==nil else{throw CloudFamilyFailure.familyArchive}
        guard [2, 3, 4, 5].contains(next.schemaVersion), next.positions.allSatisfy({ $0.quantity > 0 && ($0.marketValue ?? 0) >= 0 }),
              Set(next.positions.map(\.id)).count == next.positions.count else { throw ImportFailure.invalidFile }
        _ = update { $0 = next; $0.schemaVersion = 5 }
    }
    func saveToken(_ value: String) {
        do { try Keychain.save(value); token = value }
        catch { errorMessage = "Não foi possível guardar a chave com segurança." }
    }
    func refreshMarket() async {
        guard !isRefreshing else { return }
        isRefreshing = true; marketMessages = []
        defer { isRefreshing = false }
        let client = MarketClient()
        let symbols = Array(Set(portfolio.positions.filter(\.isListed).map(\.symbol) + portfolio.watchlist)).sorted()
        let requested = symbols.isEmpty ? ["PETR4", "VALE3", "ITUB4"] : Array(symbols.prefix(30))
        var quotes: [MarketQuote] = []
        for symbol in requested {
            if Task.isCancelled { return }
            do { quotes.append(try await client.quote(symbol: symbol, token: token)) }
            catch is CancellationError { return }
            catch { marketMessages.append("\(symbol): \(error.localizedDescription)") }
        }
        // Market prices are separate from the imported custody snapshot.
        // Never rewrite the historical B3 position with a mixed-date quote.
        var bySymbol = Dictionary(uniqueKeysWithValues: marketQuotes.map { ($0.symbol, $0) })
        for quote in quotes { bySymbol[quote.symbol] = quote }
        marketQuotes = bySymbol.values.sorted { $0.symbol < $1.symbol }
        await refreshIndicators()
    }

    func revaluePositions(positionID: String? = nil) async -> String {
        guard !isRefreshing else { return "Já há uma consulta em andamento." }
        let positions = portfolio.positions.filter {
            $0.supportsMarketValuation && (positionID == nil || $0.id == positionID)
        }
        guard !positions.isEmpty else { return "Nenhuma posição elegível nesta visão." }
        let revision = portfolioRevision
        let scope = familyScope
        let ids = Set(positions.map(\.id))
        let symbols = Set(positions.map(\.symbol)).sorted()
        let accessToken = token
        isRefreshing = true
        defer { isRefreshing = false }
        let client = MarketClient()
        var quotes: [String: MarketQuote] = [:]
        for offset in stride(from: 0, to: symbols.count, by: 6) {
            guard !Task.isCancelled else { return "Consulta cancelada." }
            let batch = symbols[offset..<min(offset + 6, symbols.count)]
            await withTaskGroup(of: MarketQuote?.self) { group in
                for symbol in batch {
                    group.addTask { try? await client.quote(symbol: symbol, token: accessToken) }
                }
                for await quote in group {
                    if let quote { quotes[quote.symbol] = quote }
                }
            }
        }
        guard !Task.isCancelled else { return "Consulta cancelada." }
        guard revision == portfolioRevision, scope == familyScope else {
            return "A carteira ou a visão mudou durante a consulta. Tente novamente."
        }
        let now = Date()
        let eligible = positions.filter { position in
            guard let quote = quotes[position.symbol] else { return false }
            var candidate = position
            return candidate.applyMarketQuote(quote, now: now)
        }
        let eligibleIDs = Set(eligible.map(\.id))
        let skipped = ids.count - eligibleIDs.count
        guard !eligibleIDs.isEmpty else { return "Nenhuma cotação válida e mais recente para aplicar." }
        guard update(wholePositions: true, { next in
            for index in next.positions.indices where eligibleIDs.contains(next.positions[index].id) {
                if let quote = quotes[next.positions[index].symbol] {
                    next.positions[index].applyMarketQuote(quote, now: now)
                }
            }
        }) else { return "Não foi possível salvar a atualização do patrimônio." }
        let summary = eligibleIDs.count == 1 ? "1 posição atualizada." : "\(eligibleIDs.count) posições atualizadas."
        return skipped == 0 ? summary : summary + " Sem nova cotação válida em \(skipped)."
    }

    func indicator(_ id: IndicatorID) -> IndicatorSeries? { indicators.first { $0.id == id } }

    private var indicatorCacheURL: URL { directory.appendingPathComponent("market-cache-v1.json") }
    private func restoreIndicatorCache() {
        guard let data = try? Data(contentsOf: indicatorCacheURL), data.count < 2_000_000,
              let cache = try? JSONDecoder().decode(MarketCache.self, from: data), cache.version == 1 else { return }
        indicators = cache.validated(at: Date())
    }
    private func saveIndicatorCache() {
        do {
            let data = try JSONEncoder().encode(MarketCache(indicators: indicators))
            try data.write(to: indicatorCacheURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch { /* Cache failure never blocks or modifies the portfolio. */ }
    }
    private func mergeIndicator(_ series: IndicatorSeries) {
        if let old = indicator(series.id), let oldLatest = old.latest, let newLatest = series.latest, newLatest.date < oldLatest.date { return }
        var next = series
        if series.indicator.series == nil, let old = indicator(series.id) {
            var points = Dictionary(uniqueKeysWithValues: old.points.map { ($0.date, $0.value) })
            for point in series.points { points[point.date] = point.value }
            next.points = points.map { IndicatorPoint(date: $0.key, value: $0.value) }.sorted { $0.date < $1.date }.suffix(120).map { $0 }
        }
        indicators.removeAll { $0.id == next.id }; indicators.append(next)
        indicators.sort { (IndicatorID.allCases.firstIndex(of: $0.id) ?? 0) < (IndicatorID.allCases.firstIndex(of: $1.id) ?? 0) }
    }
    func refreshIndicators(force: Bool = false) async {
        guard !isRefreshingIndicators, !ProcessInfo.processInfo.arguments.contains("--disable-market-network") else { return }
        if !force, indicators.count == IndicatorID.allCases.count,
           let oldest = indicators.map(\.fetchedAt).min(), Date().timeIntervalSince(oldest) < 15 * 60 { return }
        isRefreshingIndicators = true; indicatorFailures = [:]; lastIndicatorAttempt = Date()
        defer { isRefreshingIndicators = false }
        let client = MarketClient()
        await withTaskGroup(of: IndicatorFetch.self) { group in
            for id in IndicatorID.allCases where id.series != nil {
                group.addTask {
                    do { return .values([try await client.indicator(id)]) }
                    catch is CancellationError { return .cancelled }
                    catch { return .failure([id], error.localizedDescription) }
                }
            }
            group.addTask {
                do { return .values(try await client.currencyIndicators()) }
                catch is CancellationError { return .cancelled }
                catch { return .failure([.usd, .eur, .bitcoin], error.localizedDescription) }
            }
            for await result in group {
                if Task.isCancelled { group.cancelAll(); break }
                switch result {
                case .values(let series):
                    for value in series { mergeIndicator(value) }
                    if series.contains(where: { $0.indicator.currencyCode != nil }) {
                        for id in [IndicatorID.usd, .eur, .bitcoin] where !series.contains(where: { $0.id == id }) {
                            indicatorFailures[id] = "O provedor não retornou uma cotação válida nesta consulta."
                        }
                    }
                case .failure(let ids, let message): for id in ids { indicatorFailures[id] = message }
                case .cancelled: break
                }
            }
        }
        if !Task.isCancelled {
            for id in IndicatorID.allCases where indicator(id) == nil && indicatorFailures[id] == nil {
                indicatorFailures[id] = "O provedor não retornou este indicador."
            }
            saveIndicatorCache()
        }
    }
    func loadIndicatorHistory(_ id: IndicatorID) async throws {
        guard id.series == nil, let current = indicator(id), current.points.count < 10 else { return }
        let points = try await MarketClient().currencyHistory(id)
        var next = current
        var byDate = Dictionary(uniqueKeysWithValues: points.map { ($0.date, $0.value) })
        for point in current.points { byDate[point.date] = point.value }
        next.points = byDate.map { .init(date: $0.key, value: $0.value) }.sorted { $0.date < $1.date }
        mergeIndicator(next); saveIndicatorCache()
    }
    func enableDailyReminder(hour: Int = 8) async {
        do {
            let center = UNUserNotificationCenter.current()
            guard try await center.requestAuthorization(options: [.alert, .sound, .badge]) else {
                errorMessage = "As notificações estão desativadas. Você pode habilitá-las nos Ajustes do iPhone."; return
            }
            let content = UNMutableNotificationContent()
            content.title = "Seu Radar iNVEST"
            content.body = "Confira a data da sua carteira, os vencimentos e as pendências do seu plano."
            content.sound = .default
            var components = DateComponents(); components.hour = hour; components.minute = 0
            try await center.add(.init(identifier: "daily-radar", content: content,
                                       trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: true)))
        } catch { errorMessage = error.localizedDescription }
    }
    func disableDailyReminder() { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["daily-radar"]) }
}

private enum IndicatorFetch: Sendable {
    case values([IndicatorSeries])
    case failure([IndicatorID], String)
    case cancelled
}

enum Keychain {
    static let service = "xiz.iNVEST.market"
    static func read() -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: "brapi", kSecReturnData as String: true]
        var data: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &data) == errSecSuccess, let data = data as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func save(_ token: String) throws {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: "brapi"]
        if token.isEmpty { SecItemDelete(query as CFDictionary); return }
        let attributes: [String: Any] = [kSecValueData as String: Data(token.utf8)]
        let update = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if update == errSecItemNotFound {
            var insert = query; insert.merge(attributes) { _, new in new }
            insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            guard SecItemAdd(insert as CFDictionary, nil) == errSecSuccess else { throw ImportFailure.invalidFile }
        } else if update != errSecSuccess { throw ImportFailure.invalidFile }
    }
}

enum DemoPortfolio {
    static func make() -> Portfolio {
        var p = Portfolio(); let date = Date()
        p.positions = [
            .init(symbol: "CDB EXEMPLO", name: "CDB · Banco Horizonte", institution: "Banco Horizonte", issuer: "Banco Horizonte", assetClass: .fixedIncome, quantity: 1, marketValue: 42000, costBasis: 40000, asOf: date, maturity: Calendar.current.date(byAdding: .day, value: 12, to: date), source: "Demonstração"),
            .init(symbol: "TESOURO IPCA+", name: "Tesouro IPCA+ · 2035", institution: "Corretora Exemplo", issuer: "Tesouro Nacional", assetClass: .fixedIncome, quantity: 10, marketValue: 24000, costBasis: 22000, asOf: date, source: "Demonstração"),
            .init(symbol: "FII EXEMPLO", name: "Fundo de imóveis · exemplo", institution: "Corretora Exemplo", issuer: "Gestora Exemplo", assetClass: .realEstate, quantity: 150, marketValue: 18000, costBasis: 17500, asOf: date, source: "Demonstração"),
            .init(symbol: "AÇÃO EXEMPLO", name: "Empresa brasileira · exemplo", institution: "Corretora Exemplo", issuer: "Empresa Exemplo", assetClass: .brazilStocks, quantity: 600, marketValue: 22800, costBasis: 21000, asOf: date, source: "Demonstração"),
            .init(symbol: "ETF EXEMPLO", name: "Índice global · exemplo", institution: "Corretora Exemplo", issuer: "Gestora Global", assetClass: .global, quantity: 30, marketValue: 13200, costBasis: 12000, asOf: date, source: "Demonstração")
        ]
        for (i, amount) in [220, 340, 280, 420].enumerated() {
            p.movements.append(.init(date: Calendar.current.date(byAdding: .day, value: -i * 3, to: date)!, symbol: "FII EXEMPLO", institution: "Corretora Exemplo", kind: .income, description: "Rendimento fictício", quantity: 150, amount: Decimal(amount)))
        }
        p.orders = [.init(symbol: "ETF EXEMPLO", kind: .buy, quantity: 5, note: "Plano ilustrativo de diversificação")]
        for i in 0..<6 {
            p.history.append(.init(date: Calendar.current.date(byAdding: .month, value: i - 5, to: date)!, total: Decimal(104000 + i * 3200), source: "Demonstração"))
        }
        return p
    }
}
