import XCTest
import CloudKit
@testable import InvestCore

private actor UploadServer {
    var rows:[String:Data]=[:]
    var calls:[[String]]=[]
    var loseFirstReply=false
    var splitOnly=false
    var failOnceName:String?
    var sleepDelays:[Double]=[]
    var progressValues:[Int]=[]
    init(loseFirstReply:Bool=false,splitOnly:Bool=false,failOnceName:String?=nil) {self.loseFirstReply=loseFirstReply;self.splitOnly=splitOnly;self.failOnceName=failOnceName}
    func save(_ chunks:[CloudPayloadChunk])throws->[String:Result<Void,Error>] {
        calls.append(chunks.map(\.name))
        if splitOnly && chunks.count>1 {throw CKError(.limitExceeded)}
        var results:[String:Result<Void,Error>]=[:]
        for chunk in chunks {
            if failOnceName==chunk.name {failOnceName=nil;results[chunk.name] = .failure(CKError(.networkFailure));continue}
            if rows[chunk.name] != nil {results[chunk.name] = .failure(CKError(.serverRecordChanged))}
            else {rows[chunk.name]=chunk.data;results[chunk.name] = .success(())}
        }
        if loseFirstReply {loseFirstReply=false;throw CKError(.networkFailure)}
        return results
    }
    func matches(_ chunk:CloudPayloadChunk)->Bool {rows[chunk.name]==chunk.data}
    func wait(_ delay:Double) {sleepDelays.append(delay)}
    func progress(_ value:Int) {progressValues.append(value)}
    func values()->(rows:Int,calls:[[String]],delays:[Double],progress:[Int]) {(rows.count,calls,sleepDelays,progressValues)}
}
final class CloudChunkUploadTests:XCTestCase {
    func testExistingRecordMustMatchPayloadZoneParentAndOwnerAlias()throws {
        let chunk=try chunks(1)[0],zone=CKRecordZone.ID(zoneName:"family",ownerName:CKCurrentUserDefaultName),root=CKRecord.ID(recordName:"root",zoneID:zone)
        let record=CloudPayloadRecord.make(chunk,zone:zone,parent:root)
        XCTAssertTrue(CloudPayloadRecord.matches(record,chunk:chunk,zone:zone,parent:root,currentOwnerIdentity:"owner"))
        XCTAssertFalse(CloudPayloadRecord.matches(record,chunk:chunk,zone:zone,parent:nil,currentOwnerIdentity:"owner"))
        XCTAssertFalse(CloudPayloadRecord.matches(record,chunk:chunk,zone:zone,parent:.init(recordName:"another-root",zoneID:zone),currentOwnerIdentity:"owner"))
        let canonical=CKRecordZone.ID(zoneName:"family",ownerName:"owner")
        XCTAssertTrue(CloudPayloadRecord.matches(record,chunk:chunk,zone:canonical,parent:.init(recordName:"root",zoneID:canonical),currentOwnerIdentity:"owner"))
        XCTAssertFalse(CloudPayloadRecord.matches(record,chunk:chunk,zone:canonical,parent:.init(recordName:"root",zoneID:canonical),currentOwnerIdentity:nil))
        XCTAssertFalse(CloudPayloadRecord.matches(record,chunk:chunk,zone:.init(zoneName:"other",ownerName:"owner"),parent:root,currentOwnerIdentity:"owner"))
        record.encryptedValues["payload"]=Data([0]) as NSData
        XCTAssertFalse(CloudPayloadRecord.matches(record,chunk:chunk,zone:zone,parent:root,currentOwnerIdentity:"owner"))
    }
    func chunks(_ count:Int=9)throws->[CloudPayloadChunk] {try CloudChunkUpload.chunks(Data(repeating:42,count:count*CloudChunkUpload.chunkBytes),prefix:"stage-fixture")}
    private func upload(_ chunks:[CloudPayloadChunk],to server:UploadServer)async throws {
        try await CloudChunkUpload.upload(chunks,save:{try await server.save($0)},matchesExisting:{chunk,_ in await server.matches(chunk)},progress:{done,_ in await server.progress(done)},sleep:{await server.wait($0)})
    }
    func testLargeOperationIsSplitByWireBudgetInsteadOfOnlyRecordCount()throws {
        let data=Data(repeating:42,count:18_000_000),chunks=try CloudChunkUpload.chunks(data,prefix:"large")
        let batches=CloudChunkUpload.batches(chunks)
        XCTAssertEqual(chunks.count,100);XCTAssertEqual(batches.count,25)
        for batch in batches {XCTAssertLessThanOrEqual(batch.count,4);XCTAssertLessThanOrEqual(batch.map(\.estimatedBytes).reduce(4096,+),CloudChunkUpload.requestBudget)}
        XCTAssertEqual(chunks.reduce(into:Data()){$0.append($1.data)},data)
        XCTAssertEqual(chunks,try CloudChunkUpload.chunks(data,prefix:"large"))
    }
    func testLostReplyRetriesExactIdsAndConfirmsExistingBytesWithoutDuplicate()async throws {
        let chunks=try chunks(5),server=UploadServer(loseFirstReply:true)
        try await upload(chunks,to:server)
        let state=await server.values()
        XCTAssertEqual(state.rows,5);XCTAssertEqual(state.calls.count,3);XCTAssertEqual(state.calls[0],state.calls[1])
        XCTAssertEqual(state.delays,[2]);XCTAssertEqual(state.progress.last,5)
        // Simulate a restart with no in-memory acknowledgement state.
        try await upload(chunks,to:server)
        let restarted=await server.values();XCTAssertEqual(restarted.rows,5)
    }
    func testServerLimitRecursivelySplitsAndStillPreservesAllBytes()async throws {
        let chunks=try chunks(4),server=UploadServer(splitOnly:true)
        try await upload(chunks,to:server)
        let state=await server.values();XCTAssertEqual(state.rows,4);XCTAssertEqual(state.calls.map(\.count),[4,2,1,1,2,1,1])
        XCTAssertEqual(state.progress.last,4)
    }
    func testPartialFailureRetriesOnlyUnconfirmedChunks()async throws {
        let chunks=try chunks(4),server=UploadServer(failOnceName:"stage-fixture-2")
        try await upload(chunks,to:server)
        let state=await server.values();XCTAssertEqual(state.rows,4);XCTAssertEqual(state.calls.count,2);XCTAssertEqual(state.calls[1],["stage-fixture-2"])
        XCTAssertEqual(state.progress,[0,3,4])
    }
    func testMissingAcknowledgementAndConflictingContentNeverSucceed()async throws {
        let chunks=try chunks(1)
        do {try await CloudChunkUpload.upload(chunks,save:{_ in [:]},matchesExisting:{_,_ in true});XCTFail("Missing ack accepted")}catch {XCTAssertEqual(error as? CloudUploadIssue,.acknowledgement)}
        do {try await CloudChunkUpload.upload(chunks,save:{batch in Dictionary(uniqueKeysWithValues:batch.map{($0.name,.failure(CKError(.serverRecordChanged)))})},matchesExisting:{_,_ in false});XCTFail("Wrong content accepted")}catch {XCTAssertEqual(error as? CloudUploadIssue,.collision)}
    }
    func testQuotaAuthenticationAndSingleChunkLimitAreNotRetried()async throws {
        let chunks=try chunks(1)
        for code:CKError.Code in [.quotaExceeded,.notAuthenticated,.permissionFailure,.limitExceeded] {
            let server=UploadServer()
            do {try await CloudChunkUpload.upload(chunks,save:{_ in throw CKError(code)},matchesExisting:{_,_ in true},sleep:{await server.wait($0)});XCTFail("Terminal error accepted")}catch {XCTAssertEqual((error as? CKError)?.code,code)}
            let state=await server.values();XCTAssertTrue(state.delays.isEmpty)
        }
    }
    func testRetryAfterIsHonoredAndLongDelayReturnsForDeferredScheduling()async throws {
        let chunks=try chunks(1),server=UploadServer()
        let error=CKError(.requestRateLimited,userInfo:[CKErrorRetryAfterKey:45])
        XCTAssertEqual(CloudKitFailure.retryDelay(error,attempt:0),45)
        XCTAssertEqual(CloudKitFailure.diagnostic(error),"CK-7")
        do {try await CloudChunkUpload.upload(chunks,save:{_ in throw error},matchesExisting:{_,_ in true},sleep:{await server.wait($0)});XCTFail("Throttle accepted")}catch {XCTAssertEqual((error as? CKError)?.code,.requestRateLimited)}
        let state=await server.values();XCTAssertTrue(state.delays.isEmpty)
        let wrapped=CKError(.partialFailure,userInfo:[CKPartialErrorsByItemIDKey:["chunk":CKError(.requestRateLimited)],CKErrorRetryAfterKey:45])
        do {try await CloudChunkUpload.upload(chunks,save:{_ in throw wrapped},matchesExisting:{_,_ in true},sleep:{await server.wait($0)});XCTFail("Wrapped throttle accepted")}catch {XCTAssertEqual(CloudKitFailure.retryDelay(error,attempt:0),45)}
    }
    func testNetworkRetryIsBoundedAndCancellationPreservesFailure()async throws {
        let chunks=try chunks(1),server=UploadServer()
        do {try await CloudChunkUpload.upload(chunks,save:{_ in throw CKError(.networkUnavailable)},matchesExisting:{_,_ in true},sleep:{await server.wait($0)});XCTFail("Offline accepted")}catch {XCTAssertEqual((error as? CKError)?.code,.networkUnavailable)}
        let state=await server.values();XCTAssertEqual(state.delays,[2,4])
        do {try await CloudChunkUpload.upload(chunks,save:{_ in throw CKError(.networkFailure)},matchesExisting:{_,_ in true},sleep:{_ in throw CancellationError()});XCTFail("Cancellation accepted")}catch {XCTAssertTrue(error is CancellationError)}
    }
}
