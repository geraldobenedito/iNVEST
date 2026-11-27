import AppKit
import CloudKit
final class Worker:NSObject,NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification:Notification) {
        Task { @MainActor in
            var output:[String:Any]=[:]
            do {
                let container=CKContainer(identifier:"iCloud.xiz.iNVEST")
                guard try await container.accountStatus() == .available else {throw NSError(domain:"Bootstrap",code:1,userInfo:[NSLocalizedDescriptionKey:"A conta iCloud deste Mac não está disponível."])}
                let db=container.privateCloudDatabase
                let zone=CKRecordZone(zoneName:"invest-schema-sharing-bootstrap")
                _ = try await db.save(zone)
                let id=CKRecord.ID(recordName:"schema-sharing-root",zoneID:zone.zoneID)
                let root:CKRecord
                do {root=try await db.record(for:id)} catch let e as CKError where e.code == .unknownItem {root=CKRecord(recordType:"FamilyRoot",recordID:id);root.encryptedValues["payload"]=Data("Schema bootstrap only — no financial data".utf8) as NSData}
                if root.share != nil {output=["shareCreated":true,"existing":true,"environment":"Development"]}
                else {
                    let share=CKShare(rootRecord:root);share.publicPermission = .none
                    share[CKShare.SystemFieldKey.title]="iNVEST — validação de esquema" as NSString
                    let result=try await db.modifyRecords(saving:[root,share],deleting:[],savePolicy:.ifServerRecordUnchanged,atomically:true)
                    for value in result.saveResults.values {_ = try value.get()}
                    output=["shareCreated":true,"environment":"Development","publicPermission":"none","invitedParticipants":0]
                }
            } catch {output=["shareCreated":false,"error":error.localizedDescription]}
            try? JSONSerialization.data(withJSONObject:output,options:[.prettyPrinted,.sortedKeys]).write(to:URL(fileURLWithPath:"/tmp/invest-sharing-bootstrap-result.json"))
            NSApplication.shared.terminate(nil)
        }
    }
}
let app=NSApplication.shared
let worker=Worker();app.delegate=worker;app.setActivationPolicy(.prohibited);app.run()
