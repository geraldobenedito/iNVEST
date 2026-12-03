import Foundation
import CloudKit
import Observation
import Network
import UIKit
import InvestCore

struct FamilySession: Codable, Equatable {
    var identity:String
    var familyID:String
    var zoneName:String
    var zoneOwner:String
    var rootName:String
    var shareName:String?
    var isOwner:Bool
    var workspace:String {identity+":"+familyID+":"+zoneOwner+":"+zoneName}
    var zone:CKRecordZone.ID { .init(zoneName:zoneName,ownerName:zoneOwner) }
    var rootID:CKRecord.ID {.init(recordName:rootName,zoneID:zone)}
}
private struct CloudHead:Codable {var familyID:String;var latest:String?;var revision:Int;var frozen=false;var migrationURL:String?;var transferTarget:String?;var transferID:String?}
private struct CloudManifest:Codable {var operationID:String;var previous:String?;var chunks:[String];var hash:String;var revision:Int}
private typealias CloudCursor=FamilySyncCursor
private struct AdmissionDraft:Codable {var name:String;var localPortfolio:Portfolio?}
struct IndividualRecovery:Codable,Sendable {var portfolio:Portfolio;var date:Date;var revision:Int;var familyName:String}
private struct RecoveryManifest:Codable {var chunks:[String];var hash:String;var date:Date}

@MainActor @Observable
final class CloudFamilyService:NSObject, CKSyncEngineDelegate {
    static let containerIdentifier="iCloud.xiz.iNVEST"
    private(set) var session:FamilySession? {
        didSet { if oldValue != session { settledHead = nil } }
    }
    // Set only after the validated remote state has been persisted and delivered with an empty outbox.
    @ObservationIgnored private var settledHead: (latest: String?, revision: Int)?
    private(set) var identity:String?
    private(set) var isBusy=false
    private(set) var isChangingWorkspace=false
    private(set) var admissionPending=false
    private(set) var recoveryProblem:String?
    private(set) var diagnosticCode:String?
    private(set) var uploadProgress:String?
    private(set) var diagnosticSummary=""
    private(set) var retryNotBefore:Date?
    @ObservationIgnored private var uploadStatistics:[String:String]=[:]
    @ObservationIgnored private var retryTask:Task<Void,Never>?
    @ObservationIgnored private var automaticRetryCount=0
    private var phase="idle"
    @ObservationIgnored private var acceptedInvitations=Set<CKRecord.ID>()
    private(set) var accountLocked=false
    private(set) var status="Modo individual"
    private(set) var problem:String?
    private(set) var share:CKShare?
    private(set) var recovery:IndividualRecovery?
    private(set) var lastSync:Date?
    private(set) var conflict:FamilyOperation?
    private(set) var conflictKeys:[String]=[]
    private(set) var isFrozen=false
    private(set) var migrationURL:URL?
    private(set) var transferTarget:String?
    private(set) var availableRecoveries:[IndividualRecovery]=[]
    private(set) var recoveredDraft:Portfolio?
    private(set) var pendingDrafts:[IndividualRecovery]=[]
    var onPortfolio:((Portfolio)->Void)?
    var onDetached:((IndividualRecovery?)->Void)?
    let database:FamilyDatabase
    @ObservationIgnored private lazy var container=CKContainer(identifier:CloudFamilyService.containerIdentifier)
    private var engines:[Int:CKSyncEngine]=[:]
    private var syncTask:Task<Void,Never>?
    private var observer:NSObjectProtocol?
    @ObservationIgnored private let networkMonitor=NWPathMonitor()
    private var remoteRefreshScheduled=false
    var admissionProgress: String? {
        guard isBusy else { return nil }
        if let uploadProgress { return uploadProgress }
        switch phase {
        case "identity", "invitation.identity": return "Verificando a conta iCloud…"
        case "invitation.accept": return "Confirmando o convite no iCloud…"
        case "invitation.root", "pull.root": return "Abrindo a família compartilhada…"
        case "pull.manifest", "pull.chunks": return downloadProgress ?? "Baixando histórico da família…"
        case "pull.validate": return "Verificando os registros recebidos…"
        case "admission.prepare": return "Preparando sua entrada…"
        case "publish.commit": return "Confirmando o envio…"
        default: return "Verificando a entrada na família…"
        }
    }
    private var downloadProgress: String?
    var waitingForRetry: Bool { retryNotBefore.map { $0 > Date() } ?? false }

    // Bound network waits without running any local state mutation in the network task.
    // A late server write is reconciled through the existing durable outbox and stable record IDs.
    private func cloudRequest<Value: Sendable>(timeout: Duration = .seconds(30), _ request: @escaping @MainActor () async throws -> Value) async throws -> Value {
        try Task.checkCancellation()
        let (stream, continuation) = AsyncThrowingStream<Value, Error>.makeStream()
        let operation = Task {
            do { continuation.yield(try await request()); continuation.finish() }
            catch { continuation.finish(throwing: error) }
        }
        let deadline = Task {
            do { try await Task.sleep(for: timeout) } catch { return }
            continuation.finish(throwing: CloudFamilyFailure.timedOut)
        }
        defer {
            deadline.cancel()
            operation.cancel()
            continuation.finish()
        }
        var iterator = stream.makeAsyncIterator()
        guard let value = try await iterator.next() else { throw CancellationError() }
        try Task.checkCancellation()
        return value
    }

    private func fetchRecord(_ id: CKRecord.ID, from db: CKDatabase) async throws -> CKRecord {
        try await cloudRequest { try await db.record(for: id) }
    }

    private func fetchChunks(_ names: [String], in zone: CKRecordZone.ID, from db: CKDatabase,
                             progress: ((Int, Int) -> Void)? = nil) async throws -> Data {
        var bytes = Data()
        let batchSize = CloudChunkUpload.maxRecords
        for offset in stride(from: 0, to: names.count, by: batchSize) {
            let end = min(offset + batchSize, names.count)
            let ids = names[offset..<end].map { CKRecord.ID(recordName: $0, zoneID: zone) }
            progress?(offset + 1, end)
            let records = try await cloudRequest { try await db.records(for: ids) }
            for id in ids {
                guard let record = try records[id]?.get(),
                      let data = record.encryptedValues["payload"] as? Data,
                      data.count < 100_000_000 - bytes.count else { throw FamilySyncIssue.payload }
                bytes.append(data)
            }
        }
        return bytes
    }

    private var activeDB:CKDatabase {session?.isOwner == true ? container.privateCloudDatabase:container.sharedCloudDatabase}
    private var disabledForTests:Bool {ProcessInfo.processInfo.arguments.contains("--ui-testing")}

    init(directory:URL) throws {
        database=try FamilyDatabase(url:directory.appendingPathComponent("family-v4.sqlite"))
        super.init()
        session=try database.value(FamilySession.self,"session",in:"installation")
        if let s=session {retryNotBefore=try database.value(Date.self,"syncRetryAfter",in:s.workspace)}
        if let diagnostic=try database.value([String:String].self,"lastSyncDiagnostic",in:"installation") {
            diagnosticSummary=diagnostic.keys.sorted().map{$0+": "+(diagnostic[$0] ?? "")}.joined(separator:"\n")
        }
        accountLocked=session != nil
        if let s=session,!s.isOwner {
            let cursor=try database.value(CloudCursor.self,"cursor",in:s.workspace)
            admissionPending=(try database.data("admission",in:s.workspace)) != nil || cursor?.containsMember(s.identity) != true
        }
        if session != nil {status="Verificando a conta iCloud…"}
        networkMonitor.pathUpdateHandler={ [weak self] path in
            guard path.status == .satisfied else{return}
            Task { @MainActor in guard let self,self.queuedCount()>0 || self.admissionPending else{return};self.scheduleSync() }
        }
        if !disabledForTests {networkMonitor.start(queue:DispatchQueue(label:"invest.family.network"))}
        observer=NotificationCenter.default.addObserver(forName:.CKAccountChanged,object:nil,queue:.main) { [weak self] _ in
            Task { @MainActor in
                guard let self else{return}
                self.engines=[:];self.availableRecoveries=[];self.pendingDrafts=[];self.identity=nil;self.settledHead=nil
                self.retryTask?.cancel();self.retryTask=nil;self.retryNotBefore=nil
                self.accountLocked=self.session != nil
                if self.session != nil {await self.resume()}
            }
        }
    }
    #if DEBUG
    func installUITestFamily(_ p:Portfolio) throws {
        guard disabledForTests,let family=p.family else{return}
        identity="ui-family-owner";accountLocked=false
        let s=FamilySession(identity:identity!,familyID:family.id,zoneName:"ui-test",zoneOwner:CKCurrentUserDefaultName,rootName:"ui-test",isOwner:true)
        session=s;try database.set(p,"portfolio",in:s.workspace);try database.setOutbox([],in:s.workspace)
        status="Família de demonstração · sem envio";onPortfolio?(p)
    }
    func installUITestPendingAdmission() {
        guard disabledForTests else{return}
        identity="ui-guest";accountLocked=false;admissionPending=true
        status="Entrada na família pendente de confirmação";problem=FamilySyncIssue.confirmation.localizedDescription
    }
    func simulateUITestAdmissionTimeout() async {
        guard disabledForTests, admissionPending, !isBusy else { return }
        isBusy = true
        problem = nil
        phase = "pull.chunks"
        downloadProgress = "Baixando histórico da família…"
        defer { isBusy = false; downloadProgress = nil }
        do {
            try await cloudRequest(timeout: .seconds(2)) {
                try await Task.sleep(for: .seconds(60))
            }
        } catch { handle(error) }
    }
    func installUITestChunkUpload(ongoing:Bool,throttled:Bool=false) throws {
        guard disabledForTests,let s=session,let before=try database.value(Portfolio.self,"portfolio",in:s.workspace) else{return}
        var next=before;next.watchlist.append("DEMO3")
        try enqueue(before:before,after:next,label:"Alteração fictícia pendente");onPortfolio?(next)
        phase="publish.chunks";uploadStatistics=["payloadBytes":"18000000","chunks":"100","confirmedChunks":"4","batchRecordLimit":"4"]
        if ongoing {isBusy=true;uploadProgress="Blocos confirmados: 4 de 100";status="Enviando alterações · 4 de 100 blocos"}
        else if throttled {handle(CKError(.requestRateLimited,userInfo:[CKErrorRetryAfterKey:45]));retryNotBefore=Date().addingTimeInterval(45);status="Envio pendente · aguardando o iCloud"}
        else {handle(CKError(.limitExceeded))}
    }
    #endif
    private func identityToken()->Data? {
        guard let token=FileManager.default.ubiquityIdentityToken else{return nil}
        return try? NSKeyedArchiver.archivedData(withRootObject:token,requiringSecureCoding:false)
    }
    func checkIdentity() async throws -> String {
        guard !disabledForTests else {throw FamilyError.invalidIdentity}
        let current:String
        do {
            let container = self.container
            let account = try await cloudRequest { try await container.accountStatus() }
            guard account == .available else {throw CloudFamilyFailure.accountUnavailable}
            current=try await cloudRequest { try await container.userRecordID() }.recordName
        }catch let error as CKError where [.networkFailure,.networkUnavailable].contains(error.code) {
            // Offline reopening is allowed only if the OS can prove the same iCloud identity.
            guard let s=session,let token=identityToken(),let saved=try database.data("verifiedToken",in:s.identity),token==saved else{throw error}
            identity=s.identity;accountLocked=false;return s.identity
        }
        if let token = identityToken(), try database.data("verifiedToken", in: current) != token {
            try database.setData(token, "verifiedToken", in: current)
        }
        identity=current
        if let session,session.identity != current {accountLocked=true;status="Outra conta iCloud está ativa";throw FamilyError.invalidIdentity}
        accountLocked=false;return current
    }
    func resume() async {
        guard !disabledForTests,session != nil,!isBusy else{return}
        isBusy=true;defer{isBusy=false;if remoteRefreshScheduled || ((queuedCount()>0 || admissionPending) && problem==nil && conflict==nil) {scheduleSync()}}
        do {
            phase="identity";_ = try await checkIdentity()
            if settledHead == nil, !admissionPending, let session,
               let p = try database.value(Portfolio.self, "portfolio", in: session.workspace) { onPortfolio?(p) }
            startEngines()
            if admissionPending {if !waitForRetryWindow() {try await finishAdmission()}} else {try await syncWork()}
        } catch is CancellationError { return }
        catch { handle(error) }
    }
    private func startEngines() {
        guard let identity else{return}
        UIApplication.shared.registerForRemoteNotifications()
        for scope in [CKDatabase.Scope.private,.shared] where engines[scope.rawValue]==nil {
            let db=scope == .private ? container.privateCloudDatabase:container.sharedCloudDatabase
            let state=try? database.value(CKSyncEngine.State.Serialization.self,"sync-\(scope.rawValue)",in:identity)
            engines[scope.rawValue]=CKSyncEngine(.init(database:db,stateSerialization:state ?? nil,delegate:self))
        }
    }
    func queuedCount()->Int {
        guard let s=session else{return 0};return (try? database.outboxCount(in:s.workspace)) ?? 0
    }
    func enqueue(before:Portfolio,after:Portfolio,label:String,duringTransition:Bool=false) throws {
        guard let s=session,!accountLocked,let actor=after.family?.people.first(where:{$0.cloudUserID==s.identity}) else {throw FamilyError.invalidIdentity}
        guard !isFrozen,(!isChangingWorkspace || duringTransition) else{throw CloudFamilyFailure.frozen}
        let original = try FamilyLedger.entities(before)
        let op=FamilyOperation(before:original,after:try FamilyLedger.entities(after),actorID:actor.id,label:label)
        guard !op.changes.isEmpty else{return}
        _ = try op.applying(to:original)
        try database.enqueue(op,portfolio:after,workspace:s.workspace)
        settledHead = nil
        status="\(queuedCount()) alteração(ões) pendente(s)"
        scheduleSync()
    }
    private func scheduleSync() {
        if isBusy {remoteRefreshScheduled=true;return}
        guard !disabledForTests,syncTask == nil,!isFrozen,!accountLocked else{return}
        if waitForRetryWindow() {return}
        remoteRefreshScheduled=false
        syncTask=Task { [weak self] in
            await self?.synchronize();self?.syncTask=nil
            if let self,(self.remoteRefreshScheduled || ((self.queuedCount()>0 || self.admissionPending) && self.problem==nil && self.conflict==nil)) {self.scheduleSync()}
        }
    }
    private func waitForRetryWindow()->Bool {
        guard let until=retryNotBefore,until>Date() else{return false}
        status="Envio pendente · aguardando o iCloud"
        scheduleRetry(at:until);return true
    }
    private func scheduleRetry(at date:Date) {
        guard !disabledForTests,let s=session,retryTask==nil else{return}
        retryNotBefore=date;try? database.set(date,"syncRetryAfter",in:s.workspace)
        retryTask=Task { [weak self] in
            do {try await Task.sleep(for:.seconds(max(0,date.timeIntervalSinceNow)))}catch{return}
            guard let self,!Task.isCancelled else{return}
            self.retryTask=nil;self.retryNotBefore=nil
            guard self.session==s else{return}
            try? self.database.remove("syncRetryAfter",in:s.workspace)
            await self.synchronize()
        }
    }
    func create(name:String,personName:String,portfolio:Portfolio) async {
        guard !isBusy,session==nil else{return}
        isChangingWorkspace=true;isBusy=true;defer{isChangingWorkspace=false;isBusy=false;if remoteRefreshScheduled || ((queuedCount()>0 || admissionPending) && problem==nil && conflict==nil) {scheduleSync()}}
        do {
            phase="create.identity";let user=try await checkIdentity()
            let principal=FamilyPerson(name:personName,cloudUserID:user)
            let p=try FamilyImport.activate(portfolio,metadata:FamilyMetadata(name:name,principal:principal),personID:principal.id)
            let familyID=p.family!.id
            let zone=CKRecordZone(zoneName:"family-"+familyID)
            _ = try await container.privateCloudDatabase.save(zone)
            let root=CKRecord(recordType:"FamilyRoot",recordID:.init(recordName:"family-root",zoneID:zone.zoneID))
            root.encryptedValues["payload"]=try FamilyCodec.encode(CloudHead(familyID:familyID,latest:nil,revision:0)) as NSData
            let saved=try await container.privateCloudDatabase.save(root)
            let s=FamilySession(identity:user,familyID:familyID,zoneName:zone.zoneID.zoneName,zoneOwner:zone.zoneID.ownerName,rootName:saved.recordID.recordName,isOwner:true)
            let op=FamilyOperation(before:[:],after:try FamilyLedger.entities(p),actorID:principal.id,label:"Criar família e revisar titularidade")
            try database.transactionThrowing {
                try database.enqueue(op,portfolio:p,workspace:s.workspace)
                try database.set(s,"session",in:"installation")
            }
            session=s
            startEngines()
            try await syncWork()
            status=recoveryProblem==nil ? "Família criada · cópia individual confirmada":"Família criada · cópia privada pendente"
        }catch {handle(error)}
    }
    func prepareShare() async throws -> CKShare {
        guard !isBusy else{throw CloudFamilyFailure.retry}
        isBusy=true
        defer{isBusy=false;if remoteRefreshScheduled || ((queuedCount()>0 || admissionPending) && problem==nil && conflict==nil) {scheduleSync()}}
        do {
            try await syncWork()
            guard queuedCount()==0,conflict==nil else{throw CloudFamilyFailure.retry}
            phase="share.prepare"
            return try await prepareShareWhileBusy()
        }catch{handle(error);throw error}
    }
    private func prepareShareWhileBusy() async throws -> CKShare {
        guard !disabledForTests,let s=session,s.isOwner,!accountLocked else {throw FamilyError.invalidIdentity}
        let db=container.privateCloudDatabase
        for attempt in 0..<3 {
            let root=try await db.record(for:s.rootID)
            if let ref=root.share {
                guard let existing=try await db.record(for:ref.recordID) as? CKShare else {throw FamilyError.corruptOperation}
                share=existing;return existing
            }
            let value=CKShare(rootRecord:root)
            value.publicPermission = .none
            value[CKShare.SystemFieldKey.title]="Família iNVEST" as NSString
            do {
                let result=try await db.modifyRecords(saving:[root,value],deleting:[],savePolicy:.ifServerRecordUnchanged,atomically:true)
                let errors=result.saveResults.values.compactMap {result -> Error? in if case .failure(let error)=result {return error};return nil}
                if let cause=CloudKitFailure.primary(errors) {throw cause}
                guard let saved=try result.saveResults[value.recordID]?.get() as? CKShare else {throw FamilyError.corruptOperation}
                var next=s;next.shareName=saved.recordID.recordName
                try database.set(next,"session",in:"installation");session=next;share=saved
                return saved
            } catch {
                let cause=CloudKitFailure.primary([error]) ?? error
                if attempt<2,let cloud=cause as? CKError,[.serverRecordChanged,.alreadyShared].contains(cloud.code) {continue}
                throw cause
            }
        }
        throw CloudFamilyFailure.retry
    }
    @discardableResult func accept(_ metadata:CKShare.Metadata,personName:String,localPortfolio:Portfolio?) async -> Bool {
        guard !isBusy else{problem="Há uma verificação em andamento. Aguarde e tente novamente.";return false}
        guard metadata.containerIdentifier==Self.containerIdentifier,let rootID=metadata.hierarchicalRootRecordID else {handle(FamilySyncIssue.admission);return false}
        let previous=session
        let continuing=previous?.rootID==rootID && previous?.isOwner==false
        if continuing, admissionPending, waitForRetryWindow() { return false }
        guard previous==nil || isFrozen || continuing else {problem="Este convite é de outra família. Sua família atual foi preservada.";return false}
        isChangingWorkspace=true;isBusy=true
        defer{isChangingWorkspace=false;isBusy=false;if remoteRefreshScheduled || ((queuedCount()>0 || admissionPending) && problem==nil && conflict==nil) {scheduleSync()}}
        do {
            phase="invitation.identity";let user=try await checkIdentity()
            if !continuing {
                phase="invitation.accept"
                let container = self.container
                let accepted:CKShare
                if metadata.participantStatus == .accepted || acceptedInvitations.contains(metadata.share.recordID) {
                    guard let existing=try await fetchRecord(metadata.share.recordID, from: container.sharedCloudDatabase) as? CKShare else{throw FamilySyncIssue.admission}
                    accepted=existing
                } else {
                    accepted=try await cloudRequest { try await container.accept(metadata) }
                    acceptedInvitations.insert(metadata.share.recordID)
                }
                guard accepted.currentUserParticipant?.permission == .readWrite else{throw CloudFamilyFailure.readOnly}
                phase="invitation.root"
                let root=try await fetchRecord(rootID, from: container.sharedCloudDatabase)
                let head=try decode(CloudHead.self,record:root)
                if let previous {guard previous.familyID==head.familyID else{throw CloudFamilyFailure.frozen}}
                let s=FamilySession(identity:user,familyID:head.familyID,zoneName:rootID.zoneID.zoneName,zoneOwner:rootID.zoneID.ownerName,rootName:rootID.recordName,shareName:accepted.recordID.recordName,isOwner:false)
                try database.transactionThrowing {
                    try database.set(AdmissionDraft(name:personName,localPortfolio:localPortfolio),"admission",in:s.workspace)
                    try database.set(s,"session",in:"installation")
                    if let previous {try database.set(previous,"admissionPreviousSession",in:s.workspace)}
                }
                session=s;share=accepted;admissionPending=true
            }
            startEngines()
            if admissionPending {try await finishAdmission()} else {try await syncWork()}
            return !admissionPending
        } catch is CancellationError {
            if admissionPending { problem = "Entrada pausada. Você pode retomar em Família." }
            return false
        } catch {
            // Apple acceptance and local admission can be resumed. Never revoke the share on a read failure.
            // A failure in the private recovery is not an invitation failure.
            handle(error)
            if let current=session,current.rootID==rootID,!admissionPending,!accountLocked,
               (try? database.value(CloudCursor.self,"cursor",in:current.workspace))?.confirmsMember(current.identity)==true {return true}
            return false
        }
    }
    private func finishAdmission() async throws {
        guard let s=session,!s.isOwner else{throw FamilySyncIssue.admission}
        admissionPending=true
        problem = nil
        phase="admission.read";try await pull(notify:false)
        guard let before=try database.value(Portfolio.self,"portfolio",in:s.workspace) else{throw FamilySyncIssue.admission}
        let draft=try database.value(AdmissionDraft.self,"admission",in:s.workspace)
        let name=draft?.name ?? before.family?.people.first{$0.cloudUserID==s.identity}?.name ?? "Integrante"
        phase="admission.prepare"
        let next=try FamilyAdmission.prepare(before,identity:s.identity,name:name,localPortfolio:draft?.localPortfolio).portfolio
        try enqueue(before:before,after:next,label:"Confirmar entrada na família",duringTransition:true)
        try await syncWork(alreadyPulled: true)
        if admissionPending {throw FamilySyncIssue.admission}
    }
    private func confirmAdmissionIfReady() throws {
        guard admissionPending,let s=session else{return}
        guard let cursor=try database.value(CloudCursor.self,"cursor",in:s.workspace),cursor.confirmsMember(s.identity) else{throw FamilySyncIssue.admission}
        // Transfer-related drafts remain durable until the destination is confirmed.
        try database.transactionThrowing {
            if let previous=try database.value(FamilySession.self,"admissionPreviousSession",in:s.workspace) {
                let pending=try database.value([FamilyOperation].self,"outbox",in:previous.workspace) ?? []
                let current=try database.value(Portfolio.self,"portfolio",in:s.workspace) ?? FamilyLedger.portfolio(cursor.rows)
                try database.enqueue(contentsOf:pending,portfolio:current,workspace:s.workspace)
                try database.setOutbox([],in:previous.workspace)
                if previous.isOwner {try database.set(previous,"previousFamilySession",in:s.workspace)}
                try database.remove("admissionPreviousSession",in:s.workspace)
            }
            try database.remove("admission",in:s.workspace)
        }
        admissionPending=false
        if let portfolio=try database.value(Portfolio.self,"portfolio",in:s.workspace) {onPortfolio?(portfolio)}
    }
    func synchronize() async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--family-admission-timeout-demo") {
            await simulateUITestAdmissionTimeout()
            return
        }
        #endif
        guard session != nil,!disabledForTests else{return}
        if waitForRetryWindow() {return}
        guard !isBusy else{remoteRefreshScheduled=true;return}
        remoteRefreshScheduled=false
        isBusy=true;defer{isBusy=false;if remoteRefreshScheduled || ((queuedCount()>0 || admissionPending) && problem==nil && conflict==nil) {scheduleSync()}}
        do {phase="identity";_ = try await checkIdentity();if admissionPending {try await finishAdmission()}else{try await syncWork()}} catch is CancellationError { return } catch { handle(error) }
    }
    private func syncWork(alreadyPulled: Bool = false) async throws {
        guard let s=session,!accountLocked else {throw FamilyError.invalidIdentity}
        if waitForRetryWindow() {return}
        if !alreadyPulled { try await pull() }
        guard session==s else{return}
        while let op=(try database.value([FamilyOperation].self,"outbox",in:s.workspace) ?? []).first {
            do {
                var attempts=0
                while true {
                    do {try await publish(op);break}
                    catch {
                        guard attempts<2,isConcurrentWrite(error) else{throw error}
                        attempts += 1;try await pull()
                    }
                }
            }catch FamilyError.conflict(let keys) {
                conflict=op;conflictKeys=keys;status="Conflito a resolver";return
            }
            try await pull()
            guard !(try database.value([FamilyOperation].self,"outbox",in:s.workspace) ?? []).contains(where:{$0.id==op.id}) else{throw FamilySyncIssue.confirmation}
        }
        let wasAdmitting = admissionPending
        try confirmAdmissionIfReady()
        conflict=nil;conflictKeys=[];lastSync=Date();problem=nil;diagnosticCode=nil
        retryTask?.cancel();retryTask=nil;retryNotBefore=nil;automaticRetryCount=0
        try database.remove("syncRetryAfter",in:s.workspace)
        status="Sincronizado"
        if wasAdmitting {
            // Open the confirmed shared wallet before doing membership and private backup work.
            remoteRefreshScheduled = true
            return
        }
        try await refreshMembership()
        guard session != nil else{return}
        if !isFrozen,queuedCount()>0 {
            let followups=try database.value([FamilyOperation].self,"outbox",in:s.workspace) ?? []
            for op in followups {
                try await publish(op)
                try await pull()
                guard !(try database.value([FamilyOperation].self,"outbox",in:s.workspace) ?? []).contains(where:{$0.id==op.id}) else{throw FamilySyncIssue.confirmation}
            }
        }
        phase="recovery"
        do {try await saveRecovery();recoveryProblem=nil}
        catch {recoveryProblem=FamilyCloudErrorText.message(error);status="Dados sincronizados · cópia privada pendente"}
        if isFrozen {status="Transferência de administração em andamento"}
        else if queuedCount()>0 {status="Alterações pendentes"}
    }
    private func pull(notify:Bool=true) async throws {
        guard let s=session else{return}
        let db = activeDB
        defer { downloadProgress = nil }
        phase="pull.root"
        let headRecord=try await accessibleRoot(s)
        let head=try decode(CloudHead.self,record:headRecord)
        guard head.familyID==s.familyID else {throw FamilyError.corruptOperation}
        guard session==s,!accountLocked,identity==s.identity else{throw FamilyError.invalidIdentity}
        isFrozen=head.frozen;migrationURL=head.migrationURL.flatMap(URL.init(string:));transferTarget=head.transferTarget
        if notify, !admissionPending, !isChangingWorkspace, let settledHead,
           settledHead.latest == head.latest, settledHead.revision == head.revision,
           try database.outboxCount(in: s.workspace) == 0 { return }
        var cursor=try database.value(CloudCursor.self,"cursor",in:s.workspace) ?? .init()
        if cursor.verifiedOperations==nil {cursor=CloudCursor()}
        var stack:[(CloudManifest,FamilyOperation,String?)]=[];var walk=head.latest;var seen=Set<String>()
        while let id=walk,id != cursor.latest {
            guard seen.insert(id).inserted,seen.count<100000 else{throw FamilySyncIssue.chain}
            downloadProgress = nil
            phase="pull.manifest"
            let record=try await fetchRecord(.init(recordName:"op-"+id,zoneID:s.zone), from: db)
            let manifest=try decode(CloudManifest.self,record:record)
            guard manifest.operationID==id else {throw FamilySyncIssue.chain}
            phase="pull.chunks"
            let bytes = try await fetchChunks(manifest.chunks, in: s.zone, from: db) { first, last in
                self.downloadProgress = "Baixando histórico · blocos \(first) a \(last) de \(manifest.chunks.count)"
            }
            let op = try await Task.detached(priority: .userInitiated) {
                guard FamilyCodec.hash(bytes) == manifest.hash else { throw FamilySyncIssue.checksum }
                return try JSONDecoder().decode(FamilyOperation.self, from: bytes)
            }.value
            guard op.id==manifest.operationID else{throw FamilySyncIssue.chain}
            stack.append((manifest,op,record.creatorUserRecordID?.recordName));walk=manifest.previous
        }
        if cursor.latest != nil && walk==nil {throw FamilySyncIssue.chain}
        phase="pull.validate"
        let baseCursor = cursor
        let operations = stack
        cursor = try await Task.detached(priority: .userInitiated) {
            var verified = baseCursor
            for (manifest, operation, author) in operations.reversed() {
                verified = try FamilySyncReplay.applying(operation, revision: manifest.revision, previous: manifest.previous,
                                                         creator: author, currentIdentity: s.identity,
                                                         currentUserAlias: CKCurrentUserDefaultName, to: verified)
            }
            return verified
        }.value
        try Task.checkCancellation()
        guard cursor.latest==head.latest,cursor.revision==head.revision else{throw FamilySyncIssue.chain}
        var portfolio=try FamilyLedger.portfolio(cursor.rows)
        let pending=try database.value([FamilyOperation].self,"outbox",in:s.workspace) ?? []
        let queue=FamilySyncReplay.unconfirmed(pending,cursor:cursor)
        var local=cursor.rows
        for op in queue {
            do {local=try op.applying(to:local)}catch FamilyError.conflict(let keys) {conflict=op;conflictKeys=keys;break}
        }
        if !queue.isEmpty, let p=try? FamilyLedger.portfolio(local) {portfolio=p}
        phase="pull.persist"
        guard session==s,!accountLocked,identity==s.identity else{throw FamilyError.invalidIdentity}
        try database.transactionThrowing {
            try database.set(cursor,"cursor",in:s.workspace)
            try database.setOutbox(queue,in:s.workspace)
            try database.set(portfolio,"portfolio",in:s.workspace)
        }
        if notify, !admissionPending, let onPortfolio {
            onPortfolio(portfolio)
            settledHead = queue.isEmpty ? (cursor.latest, cursor.revision) : nil
        }
        if head.frozen {status="Transferência de administração em andamento"}
    }
    private func isConcurrentWrite(_ error:Error)->Bool {
        if case CloudFamilyFailure.retry=error {return true}
        return (CloudKitFailure.primary([error]) as? CKError)?.code == .serverRecordChanged
    }
    private func verifySaves(_ results:[CKRecord.ID:Result<CKRecord,Error>]) throws {
        let errors=results.values.compactMap {value -> Error? in if case .failure(let error)=value {return error};return nil}
        if let cause=CloudKitFailure.primary(errors) {throw cause}
    }
    private func publish(_ operation:FamilyOperation) async throws {
        guard let s=session else{throw FamilyError.invalidIdentity}
        defer{uploadProgress=nil}
        phase="publish.root"
        let db = activeDB
        let root=try await fetchRecord(s.rootID, from: db)
        var head=try decode(CloudHead.self,record:root)
        guard !head.frozen else{throw CloudFamilyFailure.frozen}
        let cursor=try database.value(CloudCursor.self,"cursor",in:s.workspace) ?? .init(latest:nil,revision:0,rows:[:])
        guard cursor.latest==head.latest else {try await pull();throw CloudFamilyFailure.retry}
        // The immutable commit record is the idempotency key, including after an interrupted response.
        do {
            let existing=try await fetchRecord(.init(recordName:"op-"+operation.id,zoneID:s.zone), from: db)
            guard existing.recordType=="FamilyCommit",try decode(CloudManifest.self,record:existing).operationID==operation.id else{throw FamilySyncIssue.chain}
            return
        }catch let error as CKError where error.code == .unknownItem { /* A new operation has no commit yet. */ }
        phase="publish.prepare";uploadProgress="Preparando os blocos para envio…"
        let prepared=try await Task.detached(priority:.userInitiated) {
            _ = try operation.applying(to:cursor.rows)
            let data=try FamilyCodec.encode(operation.rebased(on:cursor.rows))
            return (data,FamilyCodec.hash(data))
        }.value
        let data=prepared.0
        guard data.count<100_000_000,session==s,!accountLocked else{throw FamilyError.corruptOperation}
        // Stable staging IDs make a retry idempotent, even after process termination or a lost reply.
        let contentHash=prepared.1
        phase="publish.chunks"
        let chunks=try await saveChunks(data,prefix:"stage-"+operation.id+"-"+contentHash,zone:s.zone,db:activeDB,parent:s.rootID)
        let manifest=CloudManifest(operationID:operation.id,previous:head.latest,chunks:chunks,hash:contentHash,revision:head.revision+1)
        let commit=CKRecord(recordType:"FamilyCommit",recordID:.init(recordName:"op-"+operation.id,zoneID:s.zone));commit.parent = .init(recordID:s.rootID,action:.none)
        commit.encryptedValues["payload"]=try FamilyCodec.encode(manifest) as NSData
        head.latest=operation.id;head.revision += 1
        root.encryptedValues["payload"]=try FamilyCodec.encode(head) as NSData
        phase="publish.commit"
        guard session==s,!accountLocked,identity==s.identity else{throw FamilyError.invalidIdentity}
        let result = try await cloudRequest {
            try await db.modifyRecords(saving: [root, commit], deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: true)
        }
        try verifySaves(result.saveResults)
    }
    private func saveChunks(_ data:Data,prefix:String,zone:CKRecordZone.ID,db:CKDatabase,parent:CKRecord.ID?) async throws -> [String] {
        let expectedSession=session,expectedIdentity=identity
        let chunks=try await Task.detached(priority:.userInitiated) {try CloudChunkUpload.chunks(data,prefix:prefix)}.value
        uploadStatistics=["payloadBytes":String(data.count),"chunks":String(chunks.count),"confirmedChunks":"0","batchRecordLimit":String(CloudChunkUpload.maxRecords)]
        defer{uploadProgress=nil}
        func checkWorkspace() throws {
            guard session==expectedSession,identity==expectedIdentity,!accountLocked else{throw FamilyError.invalidIdentity}
        }
        try await CloudChunkUpload.upload(chunks,save:{batch in
            try checkWorkspace()
            let records=batch.map {CloudPayloadRecord.make($0,zone:zone,parent:parent)}
            let result = try await self.cloudRequest {
                try await db.modifyRecords(saving: records, deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: false)
            }
            try checkWorkspace()
            return Dictionary(uniqueKeysWithValues:result.saveResults.map{id,result in (id.recordName,result.map{_ in ()})})
        },matchesExisting:{chunk,error in
            try checkWorkspace()
            let fromError=(error as? CKError)?.serverRecord
            let stored:CKRecord
            if let fromError,fromError.encryptedValues["payload"] as? Data != nil {stored=fromError}
            else {stored=try await self.fetchRecord(.init(recordName:chunk.name,zoneID:zone), from:db)}
            try checkWorkspace()
            return CloudPayloadRecord.matches(stored,chunk:chunk,zone:zone,parent:parent,currentOwnerIdentity:expectedSession?.isOwner==true ? expectedIdentity:nil)
        },progress:{done,total in
            self.uploadStatistics["confirmedChunks"]=String(done)
            self.uploadProgress="Blocos confirmados: \(done) de \(total)"
            if self.phase.hasPrefix("publish") {self.status="Enviando alterações · \(done) de \(total) blocos"}
        },retrying:{seconds in
            self.uploadProgress="Aguardando o iCloud · nova tentativa em \(Int(ceil(seconds))) s"
        })
        try checkWorkspace()
        return chunks.map(\.name)
    }
    private func decode<T:Decodable>(_ type:T.Type,record:CKRecord) throws -> T {
        guard let bytes=record.encryptedValues["payload"] as? Data else{throw FamilyError.corruptOperation}
        return try JSONDecoder().decode(type,from:bytes)
    }
    private func refreshMembership() async throws {
        guard let s=session else{return}
        let root=try await activeDB.record(for:s.rootID)
        guard let ref=root.share else {
            share=nil
            if s.isOwner,!isFrozen,let p=try database.value(Portfolio.self,"portfolio",in:s.workspace),var family=p.family,family.people.contains(where:{$0.id != family.principalID && !$0.inactive}) {
                for index in family.people.indices where family.people[index].id != family.principalID {family.people[index].inactive=true}
                var next=p;next.family=family;try enqueue(before:p,after:next,label:"Encerrar acesso dos convidados",duringTransition:true);onPortfolio?(next)
            }
            return
        }
        let value=try await activeDB.record(for:ref.recordID) as! CKShare;share=value
        guard s.isOwner || value.currentUserParticipant?.permission == .readWrite || isFrozen else {throw CloudFamilyFailure.readOnly}
        guard let p=try database.value(Portfolio.self,"portfolio",in:s.workspace),var family=p.family else{return}
        let accepted=Set(value.participants.filter{$0.acceptanceStatus == .accepted}.compactMap{$0.userIdentity.userRecordID?.recordName})
        let previous=Set(try database.value([String].self,"acceptedMembers",in:s.workspace) ?? [])
        if accepted != previous {
            try database.set(accepted.sorted(), "acceptedMembers", in: s.workspace)
        }
        guard !isFrozen else{return}
        let before=p
        for index in family.people.indices where family.people[index].id != family.principalID {
            if previous.contains(family.people[index].cloudUserID),!accepted.contains(family.people[index].cloudUserID) {family.people[index].inactive=true}
        }
        if family != p.family {
            var next=p;next.family=family
            // Never infer economic transfers: inactive shares simply leave current totals.
            try enqueue(before:before,after:next,label:"Atualizar composição familiar",duringTransition:true)
            onPortfolio?(next)
        }
    }
    private func saveRecovery() async throws {
        guard let s=session,let cursor=try database.value(CloudCursor.self,"cursor",in:s.workspace) else{return}
        let pending=try database.value(IndividualRecovery.self,"recovery",in:s.workspace)
        let snapshot: IndividualRecovery
        if let pending, pending.revision == cursor.revision {
            snapshot = pending
        } else {
            let familyPortfolio = try FamilyLedger.portfolio(cursor.rows)
            guard let family = familyPortfolio.family,
                  let person = family.people.first(where: { $0.cloudUserID == s.identity }) else { return }
            snapshot = IndividualRecovery(portfolio: FamilyLedger.recovery(familyPortfolio, personID: person.id),
                                          date: Date(), revision: cursor.revision, familyName: family.name)
            try database.set(snapshot, "recovery", in: s.workspace)
        }
        recovery=snapshot
        let zone=CKRecordZone(zoneName:"IndividualRecovery")
        _ = try await container.privateCloudDatabase.save(zone)
        let prepared=try await Task.detached(priority:.userInitiated) {let data=try FamilyCodec.encode(snapshot);return (data,FamilyCodec.hash(data))}.value
        let data=prepared.0,contentHash=prepared.1
        let id=CKRecord.ID(recordName:"recovery-"+s.familyID,zoneID:zone.zoneID)
        let old:CKRecord?
        do {old=try await container.privateCloudDatabase.record(for:id)}catch let error as CKError where error.code == .unknownItem {old=nil}
        let oldManifest=old.flatMap{try? decode(RecoveryManifest.self,record:$0)}
        guard session==s,identity==s.identity,!accountLocked else{throw FamilyError.invalidIdentity}
        if oldManifest?.hash==contentHash,oldManifest?.date==snapshot.date {
            if privateRecoveryConfirmed() != snapshot.date {
                try database.set(snapshot.date, "privateRecoveryConfirmed", in: s.workspace)
            }
            return
        }
        let names=try await saveChunks(data,prefix:"recovery-"+s.familyID+"-"+contentHash,zone:zone.zoneID,db:container.privateCloudDatabase,parent:nil)
        let record=old ?? CKRecord(recordType:"IndividualRecovery",recordID:id)
        record.encryptedValues["payload"]=try FamilyCodec.encode(RecoveryManifest(chunks:names,hash:contentHash,date:snapshot.date)) as NSData
        guard session==s,identity==s.identity,!accountLocked else{throw FamilyError.invalidIdentity}
        _ = try await container.privateCloudDatabase.save(record)
        guard session==s,identity==s.identity,!accountLocked else{throw FamilyError.invalidIdentity}
        try database.set(snapshot.date,"privateRecoveryConfirmed",in:s.workspace)
        if let oldManifest {
            let obsolete=Array(Set(oldManifest.chunks).subtracting(names)).sorted()
            for offset in stride(from:0,to:obsolete.count,by:100) {
                guard session==s,identity==s.identity,!accountLocked else{break}
                let ids=obsolete[offset..<min(obsolete.count,offset+100)].map{CKRecord.ID(recordName:$0,zoneID:zone.zoneID)}
                _ = try? await container.privateCloudDatabase.modifyRecords(saving:[],deleting:ids,atomically:false)
            }
        }
    }
    private func accessibleRoot(_ s:FamilySession) async throws -> CKRecord {
        do {return try await fetchRecord(s.rootID, from:activeDB)}catch let error as CKError {
            if [.zoneNotFound,.unknownItem,.permissionFailure,.userDeletedZone].contains(error.code) {
                if admissionPending {throw FamilySyncIssue.admission}
                throw CloudFamilyFailure.accessRevoked
            }
            throw error
        }
    }
    func discoverRecoveries() async {
        guard !isBusy,session==nil else{return}
        isBusy=true;defer{isBusy=false;if remoteRefreshScheduled || ((queuedCount()>0 || admissionPending) && problem==nil && conflict==nil) {scheduleSync()}}
        do {
            let recoveryIdentity = try await checkIdentity()
            pendingDrafts = try database.value([IndividualRecovery].self, "pendingOwnDrafts", in: recoveryIdentity) ?? []
            let db = container.privateCloudDatabase
            let zone=CKRecordZone.ID(zoneName:"IndividualRecovery",ownerName:CKCurrentUserDefaultName)
            var token: CKServerChangeToken?
            var manifestIDs = Set<CKRecord.ID>()
            var more = true
            phase = "recovery.discover"
            while more {
                let pageToken = token
                let result = try await cloudRequest { try await db.recordZoneChanges(inZoneWith: zone, since: pageToken, desiredKeys: []) }
                for (id, value) in result.modificationResultsByID {
                    if try value.get().record.recordType == "IndividualRecovery" { manifestIDs.insert(id) }
                }
                for deletion in result.deletions { manifestIDs.remove(deletion.recordID) }
                token = result.changeToken
                more = result.moreComing
            }
            var snapshots:[IndividualRecovery]=[]
            for id in manifestIDs {
                guard session == nil, identity == recoveryIdentity else { throw FamilyError.invalidIdentity }
                let record = try await fetchRecord(id, from: db)
                let manifest = try decode(RecoveryManifest.self, record: record)
                let bytes = try await fetchChunks(manifest.chunks, in: zone, from: db)
                let snapshot = try await Task.detached(priority: .userInitiated) {
                    guard FamilyCodec.hash(bytes) == manifest.hash else { throw FamilyError.corruptOperation }
                    return try JSONDecoder().decode(IndividualRecovery.self, from: bytes)
                }.value
                snapshots.append(snapshot)
            }
            try Task.checkCancellation()
            guard session == nil, identity == recoveryIdentity else { throw FamilyError.invalidIdentity }
            availableRecoveries=snapshots.sorted{$0.date>$1.date}
            pendingDrafts = try database.value([IndividualRecovery].self, "pendingOwnDrafts", in: recoveryIdentity) ?? []
            problem=nil
        }catch let error as CKError where error.code == .zoneNotFound {availableRecoveries=[];problem="Nenhuma cópia individual encontrada nesta conta."}
        catch {handle(error)}
    }
    func beginTransfer(to personID:String) async {
        guard let s=session,s.isOwner,!isBusy,!isFrozen else{return}
        isBusy=true;defer{isBusy=false;if remoteRefreshScheduled || ((queuedCount()>0 || admissionPending) && problem==nil && conflict==nil) {scheduleSync()}}
        do {
            try await syncWork()
            guard queuedCount()==0,let p=try database.value(Portfolio.self,"portfolio",in:s.workspace),let target=p.family?.people.first(where:{$0.id==personID && !$0.inactive && $0.cloudUserID != s.identity}) else{throw FamilyError.invalidMembership}
            let value=try await loadShare()
            guard value.participants.contains(where:{$0.userIdentity.userRecordID?.recordName==target.cloudUserID && $0.acceptanceStatus == .accepted}) else{throw FamilyError.invalidMembership}
            let root=try await activeDB.record(for:s.rootID);var head=try decode(CloudHead.self,record:root)
            head.frozen=true;head.transferTarget=target.cloudUserID;head.transferID=UUID().uuidString
            root.encryptedValues["payload"]=try FamilyCodec.encode(head) as NSData
            let frozen=try await activeDB.modifyRecords(saving:[root],deleting:[],savePolicy:.ifServerRecordUnchanged)
            for result in frozen.saveResults.values {_ = try result.get()}
            isFrozen=true;transferTarget=target.cloudUserID
            for participant in value.participants where participant.role != .owner {participant.permission=participant.userIdentity.userRecordID?.recordName==target.cloudUserID ? .readWrite:.readOnly}
            _ = try await activeDB.save(value);share=value
            status="Aguardando o novo responsável concluir a migração"
        }catch{handle(error)}
    }
    func cancelTransfer() async {
        guard let s=session,s.isOwner,isFrozen,migrationURL==nil,!isBusy else{return}
        isBusy=true;defer{isBusy=false;if remoteRefreshScheduled || ((queuedCount()>0 || admissionPending) && problem==nil && conflict==nil) {scheduleSync()}}
        do {
            let value=try await loadShare()
            for participant in value.participants where participant.role != .owner {participant.permission = .readWrite}
            _ = try await activeDB.save(value)
            let root=try await activeDB.record(for:s.rootID);var head=try decode(CloudHead.self,record:root)
            guard head.frozen,head.migrationURL==nil else{throw CloudFamilyFailure.frozen}
            head.frozen=false;head.transferTarget=nil;head.transferID=nil
            root.encryptedValues["payload"]=try FamilyCodec.encode(head) as NSData
            let result=try await activeDB.modifyRecords(saving:[root],deleting:[],savePolicy:.ifServerRecordUnchanged)
            for saved in result.saveResults.values {_ = try saved.get()}
            isFrozen=false;transferTarget=nil;problem=nil;share=value;status="Transferência cancelada · edições liberadas"
        }catch{handle(error)}
    }
    func completeTransfer() async {
        guard let old=session,isFrozen,transferTarget==identity,!isBusy else{return}
        isChangingWorkspace=true;isBusy=true;defer{isChangingWorkspace=false;isBusy=false;if remoteRefreshScheduled || ((queuedCount()>0 || admissionPending) && problem==nil && conflict==nil) {scheduleSync()}}
        var installedDestination:FamilySession?
        do {
            _ = try await checkIdentity();try await pull(notify:false)
            guard let cursor=try database.value(CloudCursor.self,"cursor",in:old.workspace) else{throw FamilyError.corruptOperation}
            var p=try FamilyLedger.portfolio(cursor.rows)
            guard let person=p.family?.people.first(where:{$0.cloudUserID==old.identity}) else{throw CloudFamilyFailure.frozen}
            let oldDB=activeDB
            let oldRoot=try await oldDB.record(for:old.rootID)
            var oldHead=try decode(CloudHead.self,record:oldRoot)
            guard oldHead.transferTarget==old.identity,let transferID=oldHead.transferID else{throw CloudFamilyFailure.frozen}
            p.family?.principalID=person.id
            let checkpoint=try database.value(FamilySession.self,"transferDestination-"+transferID,in:old.workspace)
            let destination:FamilySession
            if let checkpoint {destination=checkpoint} else {
                let zone=CKRecordZone(zoneName:"family-"+old.familyID+"-"+UUID().uuidString)
                _ = try await container.privateCloudDatabase.save(zone)
                let root=CKRecord(recordType:"FamilyRoot",recordID:.init(recordName:"family-root",zoneID:zone.zoneID))
                root.encryptedValues["payload"]=try FamilyCodec.encode(CloudHead(familyID:old.familyID,latest:nil,revision:0)) as NSData
                _ = try await container.privateCloudDatabase.save(root)
                destination=FamilySession(identity:old.identity,familyID:old.familyID,zoneName:zone.zoneID.zoneName,zoneOwner:zone.zoneID.ownerName,rootName:"family-root",isOwner:true)
                let op=FamilyOperation(before:[:],after:try FamilyLedger.entities(p),actorID:person.id,label:"Migrar família para novo responsável")
                try database.transactionThrowing {
                    try database.enqueue(op,portfolio:p,workspace:destination.workspace)
                    try database.set(destination,"transferDestination-"+transferID,in:old.workspace)
                }
            }
            session=destination;isFrozen=false
            let queue=try database.value([FamilyOperation].self,"outbox",in:destination.workspace) ?? []
            for op in queue {try await pull(notify:false);try await publish(op)}
            try database.setOutbox([],in:destination.workspace)
            try await pull(notify:false)
            let invitation=try await prepareShareWhileBusy()
            guard let url=invitation.url else{throw FamilyError.corruptOperation}
            if oldHead.migrationURL==nil {
                oldHead.migrationURL=url.absoluteString
                oldRoot.encryptedValues["payload"]=try FamilyCodec.encode(oldHead) as NSData
                let commit=try await oldDB.modifyRecords(saving:[oldRoot],deleting:[],savePolicy:.ifServerRecordUnchanged)
                for result in commit.saveResults.values {_ = try result.get()}
            }
            let pending=try database.value([FamilyOperation].self,"outbox",in:old.workspace) ?? []
            let current=try database.value(Portfolio.self,"portfolio",in:destination.workspace) ?? p
            try database.transactionThrowing {
                try database.enqueue(contentsOf:pending,portfolio:current,workspace:destination.workspace)
                try database.setOutbox([],in:old.workspace)
                try database.set(old,"previousFamilySession",in:destination.workspace)
                try database.set(destination,"session",in:"installation")
            }
            installedDestination=destination
            share=invitation;migrationURL=nil;transferTarget=nil;startEngines()
            try await pull();try await saveRecovery();status="Novo responsável ativo · envie novos convites aos demais adultos"
        }catch {
            if let installedDestination {session=installedDestination;isFrozen=false;migrationURL=nil;transferTarget=nil}
            else {session=old;isFrozen=true;try? database.set(old,"session",in:"installation")}
            handle(error)
        }
    }
    func remoteEntity(_ key:String)->FamilyEntity? {
        guard let s=session else{return nil};return (try? database.value(CloudCursor.self,"cursor",in:s.workspace))?.rows[key]
    }
    func privateRecoveryConfirmed()->Date? {guard let s=session else{return nil};return try? database.value(Date.self,"privateRecoveryConfirmed",in:s.workspace)}
    func resolveConflict(useLocal:Bool) {
        guard let s=session,let conflict else{return}
        do {
            var queue=try database.value([FamilyOperation].self,"outbox",in:s.workspace) ?? []
            guard let index=queue.firstIndex(where:{$0.id==conflict.id}) else{return}
            if useLocal {let cursor=try database.value(CloudCursor.self,"cursor",in:s.workspace)!;queue[index]=conflict.rebased(on:cursor.rows)}
            else {queue.remove(at:index)}
            try database.setOutbox(queue,in:s.workspace)
            settledHead = nil
            self.conflict=nil;conflictKeys=[];scheduleSync()
        }catch{handle(error)}
    }
    func leave(useLastCopy:Bool=false) async {
        guard let s=session,!s.isOwner,!isBusy else{return}
        isBusy=true;defer{isBusy=false;if remoteRefreshScheduled || ((queuedCount()>0 || admissionPending) && problem==nil && conflict==nil) {scheduleSync()}}
        do {
            if !useLastCopy {
                try await syncWork()
                guard queuedCount()==0,conflict==nil else{throw FamilyError.conflict(conflictKeys)}
            }
            let value:CKShare
            if let share {value=share}else{value=try await loadShare()}
            guard let participant=value.currentUserParticipant else{throw FamilyError.invalidMembership}
            value.removeParticipant(participant)
            _ = try await activeDB.save(value)
            try detach()
        }catch{handle(error)}
    }
    private func loadShare() async throws -> CKShare {
        guard let s=session else{throw FamilyError.invalidMembership}
        let root=try await activeDB.record(for:s.rootID)
        guard let ref=root.share else{throw FamilyError.invalidMembership}
        return try await activeDB.record(for:ref.recordID) as! CKShare
    }
    func removeParticipant(_ recordName:String) async {
        guard session?.isOwner == true,!isBusy else{return}
        isBusy=true;defer{isBusy=false;if remoteRefreshScheduled || ((queuedCount()>0 || admissionPending) && problem==nil && conflict==nil) {scheduleSync()}}
        do {let value=try await loadShare();guard let p=value.participants.first(where:{$0.userIdentity.userRecordID?.recordName==recordName && $0.role != .owner}) else{throw FamilyError.invalidMembership};value.removeParticipant(p);_ = try await activeDB.save(value);share=value;try await refreshMembership()}catch{handle(error)}
    }
    func closeFamily() async {
        guard let s=session,s.isOwner,!isBusy,!isFrozen else{return}
        isBusy=true;defer{isBusy=false;if remoteRefreshScheduled || ((queuedCount()>0 || admissionPending) && problem==nil && conflict==nil) {scheduleSync()}}
        do {
            try await syncWork()
            guard queuedCount()==0,conflict==nil else{throw FamilyError.conflict(conflictKeys)}
            _ = try await container.privateCloudDatabase.deleteRecordZone(withID:s.zone);try detach()
        }catch{handle(error)}
    }
    var hasPreviousOwnedShare:Bool {
        guard let s=session else{return false}
        return (try? database.value(FamilySession.self,"previousFamilySession",in:s.workspace))?.isOwner == true
    }
    func closePreviousShare() async {
        guard let s=session,!isBusy else{return}
        isBusy=true;defer{isBusy=false}
        do {
            try await syncWork()
            guard queuedCount()==0,conflict==nil else{throw FamilyError.conflict(conflictKeys)}
            guard let previous=try database.value(FamilySession.self,"previousFamilySession",in:s.workspace),previous.isOwner,let p=try database.value(Portfolio.self,"portfolio",in:s.workspace),let family=p.family else{throw FamilyError.invalidMembership}
            let currentShare=try await loadShare()
            let accepted=Set(currentShare.participants.filter{$0.acceptanceStatus == .accepted}.compactMap{$0.userIdentity.userRecordID?.recordName}).union([s.identity,family.people.first{$0.id==family.principalID}?.cloudUserID ?? ""])
            guard family.people.filter({!$0.inactive}).allSatisfy({accepted.contains($0.cloudUserID)}) else{throw CloudFamilyFailure.awaitingParticipants}
            _ = try await container.privateCloudDatabase.deleteRecordZone(withID:previous.zone)
            try database.clearWorkspace(previous.workspace)
            try database.remove("previousFamilySession",in:s.workspace)
            status="Compartilhamento anterior encerrado"
        }catch{handle(error)}
    }
    private func detach() throws {
        guard let s=session else{return}
        let snapshot=try database.value(IndividualRecovery.self,"recovery",in:s.workspace)
        if queuedCount()>0,let local=try database.value(Portfolio.self,"portfolio",in:s.workspace),let person=local.family?.people.first(where:{$0.cloudUserID==s.identity}) {
            let draft=FamilyLedger.recovery(local,personID:person.id)
            let record=IndividualRecovery(portfolio:draft,date:Date(),revision:0,familyName:local.family?.name ?? "Família")
            var drafts=try database.value([IndividualRecovery].self,"pendingOwnDrafts",in:s.identity) ?? []
            drafts.append(record);try database.set(drafts,"pendingOwnDrafts",in:s.identity)
            recoveredDraft=draft;pendingDrafts=drafts
        }
        // Keep only the person's recovered data and private recovery, not the old shared cache.
        try database.transactionThrowing {try database.clearWorkspace(s.workspace);if let snapshot {try database.set(snapshot,"recovered-"+s.familyID,in:s.identity)};try database.remove("session",in:"installation")}
        session=nil;share=nil;admissionPending=false;recoveryProblem=nil;conflict=nil;conflictKeys=[];engines=[:];isFrozen=false;migrationURL=nil;transferTarget=nil;accountLocked=false;status="Família desconectada · dados individuais recuperados";recovery=snapshot
        retryTask?.cancel();retryTask=nil;retryNotBefore=nil;automaticRetryCount=0
        onDetached?(snapshot)
    }
    private func handle(_ error:Error) {
        if case CloudFamilyFailure.accessRevoked=error,session != nil {
            do {try detach();problem="O acesso à família foi encerrado. Recuperamos a última cópia individual disponível."}catch{problem=error.localizedDescription}
            return
        }
        if case FamilyError.invalidIdentity=error {accountLocked=true}
        let cause=CloudKitFailure.primary([error]) ?? error
        diagnosticCode=(cause as? FamilySyncIssue)?.rawValue ?? (cause as? CloudUploadIssue)?.rawValue ?? CloudKitFailure.diagnostic(cause) ?? "FAM-"+phase
        var diagnostic=uploadStatistics
        diagnostic["stage"]=phase;diagnostic["code"]=diagnosticCode;diagnostic["time"]=ISO8601DateFormatter().string(from:Date())
        diagnostic["build"]=Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "?"
        let didTimeOut: Bool
        if case CloudFamilyFailure.timedOut = cause { didTimeOut = true } else { didTimeOut = false }
        if let seconds = didTimeOut ? 15 : CloudKitFailure.retryDelay(error,attempt:automaticRetryCount) {
            diagnostic["retryAfterSeconds"]=String(seconds)
            if automaticRetryCount<5,seconds<31_536_000 {
                let delay=max(15,pow(2,Double(automaticRetryCount))*15,seconds)
                automaticRetryCount += 1;scheduleRetry(at:Date().addingTimeInterval(delay))
            }
        }
        diagnosticSummary=diagnostic.keys.sorted().map{key in key+": "+(diagnostic[key] ?? "")}.joined(separator:"\n")
        try? database.set(diagnostic,"lastSyncDiagnostic",in:"installation")
        problem=FamilyCloudErrorText.message(cause)
        if !(cause is FamilySyncIssue) {problem=(problem ?? "Não foi possível sincronizar.")+" Código: "+(diagnosticCode ?? "FAM-unknown")+". Etapa: "+phase+"."}
        if admissionPending {status="Entrada na família pendente de confirmação";return}
        status=conflict != nil ? "Conflito a resolver":queuedCount()>0 ? "Alterações pendentes · sem confirmação de envio":"Sincronização indisponível"
    }
    nonisolated func handleEvent(_ event:CKSyncEngine.Event,syncEngine:CKSyncEngine) async {await receive(event,engine:syncEngine)}
    private func receive(_ event:CKSyncEngine.Event,engine:CKSyncEngine) {
        let scope=engine.database.databaseScope.rawValue
        switch event {
        case .stateUpdate(let update):if let identity {try? database.set(update.stateSerialization,"sync-\(scope)",in:identity)}
        case .accountChange(let change):
            switch change.changeType {
            case .signOut,.switchAccounts:
                accountLocked=session != nil
                if session != nil {status="Conta iCloud alterada · acesso bloqueado";onPortfolio?(Portfolio())}
            case .signIn:break
            @unknown default:break
            }
        case .fetchedRecordZoneChanges(let changes):
            if changes.modifications.contains(where:{$0.record.recordType=="FamilyRoot"}) {remoteRefreshScheduled=true}
        case .didFetchChanges:
            if remoteRefreshScheduled || queuedCount()>0 {remoteRefreshScheduled=false;Task { [weak self] in await self?.synchronize() }}
        case .fetchedDatabaseChanges(let changes):
            if let s=session,changes.deletions.contains(where:{$0.zoneID==s.zone}) {do{try detach()}catch{handle(error)}}
        default:break
        }
    }
    nonisolated func nextRecordZoneChangeBatch(_ context:CKSyncEngine.SendChangesContext,syncEngine:CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {nil}
}

enum CloudFamilyFailure:LocalizedError {
    case accountUnavailable,readOnly,frozen,retry,accessRevoked,awaitingParticipants,familyArchive,timedOut
    var errorDescription:String? {switch self {
    case .familyArchive:"Este é um arquivo completo da família. Para restaurar em modo individual, exporte o backup individual em Ajustes. O arquivo familiar não substitui automaticamente o compartilhamento iCloud."
    case .timedOut: "O iCloud demorou a responder. Você pode continuar depois em Família. Os dados salvos continuam preservados."
    case .awaitingParticipants:"Todos os integrantes ativos precisam aceitar o novo compartilhamento antes de encerrar o anterior."
    case .accessRevoked:"O compartilhamento foi encerrado. Sua última cópia individual disponível foi preservada."
    case .accountUnavailable:"Entre no iCloud nos Ajustes do aparelho para ativar a família. O modo individual permanece disponível."
    case .readOnly:"Este convite não permite editar. Peça ao responsável acesso de leitura e escrita."
    case .frozen:"A família está em migração. Aguarde a conclusão antes de enviar alterações."
    case .retry:"Há novas alterações na família. Atualize e tente sincronizar novamente; suas alterações estão preservadas."
    }}
}


enum FamilyCloudErrorText {
    static func message(_ error:Error)->String {
        let cause=CloudKitFailure.primary([error]) ?? error
        let description=cause.localizedDescription.lowercased()
        if description.contains("production schema") || description.contains("cannot create new type") {
            return "O esquema de compartilhamento ainda não foi publicado neste ambiente iCloud (incluindo cloudkit.share). Seus dados estão preservados. A configuração do serviço precisa ser concluída para liberar os convites."
        }
        guard let cloud=cause as? CKError else{return cause.localizedDescription}
        if let errors=cloud.partialErrorsByItemID?.values,let item=errors.first(where:{$0.localizedDescription.lowercased().contains("production schema")}) {return message(item)}
        switch cloud.code {
        case .networkFailure,.networkUnavailable,.serviceUnavailable,.requestRateLimited,.zoneBusy:
            return "O iCloud está indisponível no momento. As alterações locais permanecem pendentes; tente sincronizar novamente quando houver conexão."
        case .limitExceeded:return "O iCloud recusou o tamanho de um lote de envio. As alterações continuam salvas neste aparelho e não foram marcadas como sincronizadas."
        case .permissionFailure:return "O iCloud não permitiu gravar no compartilhamento. Confira o acesso concedido pelo responsável; seus registros locais foram preservados."
        case .quotaExceeded:return "O iCloud não tem espaço suficiente para concluir esta operação. Confira o armazenamento da conta; suas alterações locais foram preservadas."
        case .notAuthenticated,.accountTemporarilyUnavailable:return "Confira sua conta iCloud nos Ajustes do aparelho e tente novamente."
        case .serverRecordChanged:return "Há alterações concorrentes no iCloud. Atualize a família e confira as versões antes de continuar."
        default:return "Não foi possível concluir a operação no iCloud. Seus registros locais foram preservados. Tente sincronizar novamente."
        }
    }
}
