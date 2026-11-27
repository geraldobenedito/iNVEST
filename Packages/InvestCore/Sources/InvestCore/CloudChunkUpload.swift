import Foundation
import CloudKit

public struct CloudPayloadChunk:Sendable,Equatable {
    public var name:String
    public var data:Data
    /// Conservative transport estimate, including base64 expansion and record metadata.
    public var estimatedBytes:Int {((data.count+2)/3)*4+8192}
}
public enum CloudUploadIssue:String,Error,LocalizedError,Sendable {
    case acknowledgement="FAM-108",collision="FAM-109"
    public var errorDescription:String? {switch self {
    case .acknowledgement:"O iCloud não confirmou todos os blocos enviados. A alteração continua pendente no aparelho. Código: FAM-108."
    case .collision:"Um bloco existente no iCloud não corresponde ao envio esperado. A alteração local foi preservada. Código: FAM-109."
    }}
}
public enum CloudPayloadRecord {
    public static func make(_ chunk:CloudPayloadChunk,zone:CKRecordZone.ID,parent:CKRecord.ID?)->CKRecord {
        let record=CKRecord(recordType:"FamilyPayload",recordID:.init(recordName:chunk.name,zoneID:zone))
        if let parent {record.parent = .init(recordID:parent,action:.none)}
        record.encryptedValues["payload"]=chunk.data as NSData
        return record
    }
    public static func matches(_ record:CKRecord,chunk:CloudPayloadChunk,zone:CKRecordZone.ID,parent:CKRecord.ID?,currentOwnerIdentity:String?)->Bool {
        func sameZone(_ a:CKRecordZone.ID,_ b:CKRecordZone.ID)->Bool {
            guard a.zoneName==b.zoneName else{return false}
            if a.ownerName==b.ownerName {return true}
            guard let currentOwnerIdentity else{return false}
            return Set([a.ownerName,b.ownerName]).isSubset(of:[CKCurrentUserDefaultName,currentOwnerIdentity])
        }
        guard record.recordType=="FamilyPayload",record.recordID.recordName==chunk.name,sameZone(record.recordID.zoneID,zone),record.encryptedValues["payload"] as? Data==chunk.data else{return false}
        if let parent,let actual=record.parent?.recordID {return actual.recordName==parent.recordName && sameZone(actual.zoneID,parent.zoneID)}
        return parent==nil && record.parent==nil
    }
}
public enum CloudChunkUpload {
    public static let chunkBytes=180_000
    public static let requestBudget=1_200_000
    public static let maxRecords=4
    public static func chunks(_ data:Data,prefix:String)throws->[CloudPayloadChunk] {
        guard data.count<100_000_000 else{throw ImportFailure.tooLarge}
        return stride(from:0,to:data.count,by:chunkBytes).map {offset in
            .init(name:prefix+"-"+String(offset/chunkBytes),data:data.subdata(in:offset..<min(data.count,offset+chunkBytes)))
        }
    }
    public static func batches(_ chunks:[CloudPayloadChunk])->[[CloudPayloadChunk]] {
        var result:[[CloudPayloadChunk]]=[],current:[CloudPayloadChunk]=[],bytes=4096
        for chunk in chunks {
            if !current.isEmpty && (current.count>=maxRecords || bytes+chunk.estimatedBytes>requestBudget) {result.append(current);current=[];bytes=4096}
            current.append(chunk);bytes += chunk.estimatedBytes
        }
        if !current.isEmpty {result.append(current)}
        return result
    }
    /// No commit may reference the chunks until all save acknowledgements are verified.
    /// Reused IDs are accepted only after exact content/parent verification by the adapter.
    public static func upload(_ chunks:[CloudPayloadChunk],
        save:([CloudPayloadChunk]) async throws->[String:Result<Void,Error>],
        matchesExisting:(CloudPayloadChunk,Error) async throws->Bool,
        progress:(Int,Int) async->Void={_,_ in},
        retrying:(Double) async->Void={_ in},
        sleep:(Double) async throws->Void={seconds in try await Task.sleep(nanoseconds:UInt64(seconds*1_000_000_000))}) async throws {
        var confirmed=Set<String>()
        guard Set(chunks.map(\.name)).count==chunks.count else{throw CloudUploadIssue.collision}
        await progress(0,chunks.count)
        func send(_ input:[CloudPayloadChunk],attempt:Int=0) async throws {
            try Task.checkCancellation()
            var pending=input.filter{!confirmed.contains($0.name)}
            guard !pending.isEmpty else{return}
            do {
                let results=try await save(pending)
                var failures:[Error]=[],remaining:[CloudPayloadChunk]=[]
                for chunk in pending {
                    guard let result=results[chunk.name] else{throw CloudUploadIssue.acknowledgement}
                    switch result {
                    case .success:confirmed.insert(chunk.name)
                    case .failure(let error):
                        let cause=CloudKitFailure.primary([error]) ?? error
                        if (cause as? CKError)?.code == .serverRecordChanged {
                            guard try await matchesExisting(chunk,cause) else{throw CloudUploadIssue.collision}
                            confirmed.insert(chunk.name)
                        } else {failures.append(error);remaining.append(chunk)}
                    }
                }
                await progress(confirmed.count,chunks.count)
                pending=remaining
                let failure=failures.first {error in
                    let code=(CloudKitFailure.primary([error]) as? CKError)?.code
                    return CloudKitFailure.retryDelay(error,attempt:attempt)==nil && code != .limitExceeded && code != .batchRequestFailed
                } ?? failures.first
                if let failure {throw failure}
            } catch {
                try Task.checkCancellation()
                let cause=CloudKitFailure.primary([error]) ?? error
                if (cause as? CKError)?.code == .limitExceeded,pending.count>1 {
                    let midpoint=pending.count/2
                    try await send(Array(pending[..<midpoint]));try await send(Array(pending[midpoint...]));return
                }
                if attempt<2,let delay=CloudKitFailure.retryDelay(error,attempt:attempt),delay<=30 {
                    await retrying(delay);try await sleep(delay);try Task.checkCancellation()
                    try await send(pending,attempt:attempt+1);return
                }
                // Keep the original wrapper: its retry-after can be stricter than the child error.
                throw error
            }
        }
        for batch in batches(chunks) {try await send(batch)}
        guard confirmed.count==chunks.count else{throw CloudUploadIssue.acknowledgement}
    }
}
