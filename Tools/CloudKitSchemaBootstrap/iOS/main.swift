import SwiftUI
import CloudKit
struct BootstrapApp:App {
    @State private var status="Preparando esquema de compartilhamento…"
    var body:some Scene {
        WindowGroup {VStack(spacing:24) {Text("iNVEST · Teste de esquema").font(.title);Text(status);Text("Development · sem leitura da carteira · sem convidados").font(.caption)}.padding().task {await bootstrap()}}
    }
    @MainActor private func bootstrap() async {
        var output:[String:Any]=[:]
        do {
            let container=CKContainer(identifier:"iCloud.xiz.iNVEST")
            guard try await container.accountStatus() == .available else {throw NSError(domain:"Bootstrap",code:1,userInfo:[NSLocalizedDescriptionKey:"Conta iCloud indisponível."])}
            let db=container.privateCloudDatabase
            let zone=CKRecordZone(zoneName:"invest-schema-sharing-bootstrap")
            _ = try await db.save(zone)
            let id=CKRecord.ID(recordName:"schema-sharing-root",zoneID:zone.zoneID)
            let root:CKRecord
            do {root=try await db.record(for:id)} catch let e as CKError where e.code == .unknownItem {root=CKRecord(recordType:"FamilyRoot",recordID:id);root.encryptedValues["payload"]=Data("Schema bootstrap only - no financial data".utf8) as NSData}
            if root.share != nil {output=["shareCreated":true,"existing":true,"environment":"Development"]}
            else {
                let share=CKShare(rootRecord:root);share.publicPermission = .none
                share[CKShare.SystemFieldKey.title]="iNVEST - validacao de esquema" as NSString
                let result=try await db.modifyRecords(saving:[root,share],deleting:[],savePolicy:.ifServerRecordUnchanged,atomically:true)
                let failures=result.saveResults.values.compactMap{r -> Error? in if case .failure(let e)=r {return e};return nil}
                if let primary=failures.first(where:{($0 as? CKError)?.code != .batchRequestFailed}) ?? failures.first {throw primary}
                output=["shareCreated":true,"environment":"Development","publicPermission":"none","invitedParticipants":0]
            }
            status="Compartilhamento de teste criado. O esquema está pronto para publicação."
        } catch {output=["shareCreated":false,"error":error.localizedDescription];status=error.localizedDescription}
        if let data=try? JSONSerialization.data(withJSONObject:output,options:[.prettyPrinted,.sortedKeys]) {
            let cache=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0]
            try? data.write(to:cache.appendingPathComponent("invest-schema-bootstrap-result.json"))
            print("INVEST_SCHEMA_BOOTSTRAP "+String(decoding:data,as:UTF8.self))
        }
    }
}
BootstrapApp.main()
