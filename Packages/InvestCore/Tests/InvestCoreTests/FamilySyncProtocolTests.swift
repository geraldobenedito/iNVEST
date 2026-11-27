import XCTest
@testable import InvestCore

final class FamilySyncProtocolTests:XCTestCase {
    let alias="__defaultOwner__"
    func initial()throws->(Portfolio,FamilyOperation,FamilySyncCursor) {
        let owner=FamilyPerson(id:"owner",name:"Ana",cloudUserID:"icloud-owner")
        var solo=Portfolio();solo.positions=[.init(id:"one",symbol:"TEST3",name:"Empresa",assetClass:.brazilStocks,quantity:10,marketValue:100)]
        var plan=LifePlan();plan.confirmed=true;solo.wealthState.plan=plan
        let p=try FamilyImport.activate(solo,metadata:.init(id:"family",name:"Casa",principal:owner),personID:owner.id)
        let op=FamilyOperation(before:[:],after:try FamilyLedger.entities(p),actorID:owner.id,label:"Criar")
        let cursor=try FamilySyncReplay.applying(op,revision:1,previous:nil,creator:"icloud-owner",currentIdentity:"icloud-guest",currentUserAlias:alias,to:.init())
        return(p,op,cursor)
    }
    func admission(_ p:Portfolio)throws->(Portfolio,FamilyOperation) {
        let next=try FamilyAdmission.prepare(p,identity:"icloud-guest",name:"Bruno",localPortfolio:nil)
        return(next.portfolio,FamilyOperation(before:try FamilyLedger.entities(p),after:try FamilyLedger.entities(next.portfolio),actorID:next.actorID,label:"Entrar"))
    }
    func testSharedDatabaseCurrentUserAliasCanConfirmGuestButCannotImpersonateOwner()throws {
        let (p,_,cursor)=try initial(),(joined,op)=try admission(p)
        let next=try FamilySyncReplay.applying(op,revision:2,previous:cursor.latest,creator:alias,currentIdentity:"icloud-guest",currentUserAlias:alias,to:cursor)
        XCTAssertTrue(next.confirmsMember("icloud-guest"))
        XCTAssertEqual(try FamilyLedger.entities(FamilyLedger.portfolio(next.rows)),try FamilyLedger.entities(joined))
        XCTAssertThrowsError(try FamilySyncReplay.applying(op,revision:2,previous:cursor.latest,creator:alias,currentIdentity:"icloud-owner",currentUserAlias:alias,to:cursor)) {XCTAssertEqual($0 as? FamilySyncIssue,.author)}
    }
    func testOwnerReadsActualGuestCreatorAndGuestReadsOwnerCreator()throws {
        let (p,_,cursor)=try initial(),(_,op)=try admission(p)
        let next=try FamilySyncReplay.applying(op,revision:2,previous:cursor.latest,creator:"icloud-guest",currentIdentity:"icloud-owner",currentUserAlias:alias,to:cursor)
        XCTAssertTrue(next.confirmsMember("icloud-guest"))
        XCTAssertThrowsError(try FamilySyncReplay.applying(op,revision:2,previous:cursor.latest,creator:nil,currentIdentity:"icloud-guest",currentUserAlias:alias,to:cursor))
    }
    func testLostPublishResponseKeepsQueueUntilRemoteReadConfirmsOperation()throws {
        let (p,_,cursor)=try initial(),(_,op)=try admission(p)
        XCTAssertEqual(FamilySyncReplay.unconfirmed([op],cursor:cursor).map(\.id),[op.id])
        let confirmed=try FamilySyncReplay.applying(op,revision:2,previous:cursor.latest,creator:"icloud-guest",currentIdentity:"icloud-owner",currentUserAlias:alias,to:cursor)
        XCTAssertTrue(FamilySyncReplay.unconfirmed([op],cursor:confirmed).isEmpty)
        // A late independent edit is retained while the admission receipt is acknowledged.
        let after=try FamilyLedger.portfolio(confirmed.rows);var changed=after;changed.positions[0].marketValue=150
        let edit=FamilyOperation(before:confirmed.rows,after:try FamilyLedger.entities(changed),actorID:"owner",label:"Editar")
        XCTAssertEqual(FamilySyncReplay.unconfirmed([op,edit],cursor:confirmed).map(\.id),[edit.id])
    }
    func testReceiptSurvivesRestartAndLaterRemoteChangesWithoutReplayingOldMutation()throws {
        let (p,_,cursor)=try initial(),(joined,op)=try admission(p)
        let confirmed=try FamilySyncReplay.applying(op,revision:2,previous:cursor.latest,creator:"icloud-guest",currentIdentity:"icloud-owner",currentUserAlias:alias,to:cursor)
        var renamed=joined;renamed.family?.people[1].name="Nome atualizado"
        let edit=FamilyOperation(before:confirmed.rows,after:try FamilyLedger.entities(renamed),actorID:"owner",label:"Nome")
        let latest=try FamilySyncReplay.applying(edit,revision:3,previous:confirmed.latest,creator:"icloud-owner",currentIdentity:"icloud-owner",currentUserAlias:alias,to:confirmed)
        let reopened=try JSONDecoder().decode(FamilySyncCursor.self,from:FamilyCodec.encode(latest))
        XCTAssertTrue(FamilySyncReplay.unconfirmed([op],cursor:reopened).isEmpty)
        XCTAssertEqual(try FamilyLedger.portfolio(reopened.rows).family?.people[1].name,"Nome atualizado")
    }
    func testInvalidAuthorOrChainCannotAcknowledgePendingChanges()throws {
        let (p,_,cursor)=try initial(),(_,op)=try admission(p)
        for creator in ["other-account",""] {
            XCTAssertThrowsError(try FamilySyncReplay.applying(op,revision:2,previous:cursor.latest,creator:creator,currentIdentity:"icloud-guest",currentUserAlias:alias,to:cursor))
        }
        XCTAssertThrowsError(try FamilySyncReplay.applying(op,revision:3,previous:cursor.latest,creator:"icloud-guest",currentIdentity:"icloud-guest",currentUserAlias:alias,to:cursor))
        XCTAssertThrowsError(try FamilySyncReplay.applying(op,revision:2,previous:"missing",creator:"icloud-guest",currentIdentity:"icloud-guest",currentUserAlias:alias,to:cursor))
        XCTAssertFalse(cursor.confirmsMember("icloud-guest"));XCTAssertEqual(FamilySyncReplay.unconfirmed([op],cursor:cursor).count,1)
    }
    func testAdmissionRetryDoesNotDuplicatePersonPortfolioOrOverwriteFamilyPlan()throws {
        let (p,_,cursor)=try initial();var solo=Portfolio()
        solo.positions=[.init(id:"mine",symbol:"TEST4",name:"Minha ação",assetClass:.brazilStocks,quantity:2,marketValue:20)]
        let next=try FamilyAdmission.prepare(p,identity:"icloud-guest",name:"Bruno",localPortfolio:solo)
        XCTAssertEqual(next.portfolio.family?.people.count,2);XCTAssertEqual(next.portfolio.positions.count,2)
        let again=try FamilyAdmission.prepare(next.portfolio,identity:"icloud-guest",name:"Bruno",localPortfolio:solo)
        XCTAssertEqual(try FamilyLedger.entities(again.portfolio),try FamilyLedger.entities(next.portfolio))
        XCTAssertFalse(cursor.confirmsMember("icloud-guest"));XCTAssertNotNil(next.portfolio.wealthState.plan)
    }
    func testTwoReplicaAdmissionAndIndependentEditsConvergeWithoutLosingPlan()throws {
        let (p,genesis,guestBase)=try initial()
        var owner=try FamilySyncReplay.applying(genesis,revision:1,previous:nil,creator:alias,currentIdentity:"icloud-owner",currentUserAlias:alias,to:.init())
        let (_,join)=try admission(p)
        var guest=try FamilySyncReplay.applying(join,revision:2,previous:guestBase.latest,creator:alias,currentIdentity:"icloud-guest",currentUserAlias:alias,to:guestBase)
        owner=try FamilySyncReplay.applying(join,revision:2,previous:owner.latest,creator:"icloud-guest",currentIdentity:"icloud-owner",currentUserAlias:alias,to:owner)
        XCTAssertEqual(owner.rows,guest.rows)
        let base=try FamilyLedger.portfolio(owner.rows)
        var ownerEdit=base;ownerEdit.positions[0].marketValue=250
        var guestEdit=base;let i=guestEdit.family!.people.firstIndex{$0.cloudUserID=="icloud-guest"}!
        guestEdit.family?.people[i].monthlyContribution=200
        let a=FamilyOperation(before:owner.rows,after:try FamilyLedger.entities(ownerEdit),actorID:"owner",label:"Avaliação")
        let b=FamilyOperation(before:guest.rows,after:try FamilyLedger.entities(guestEdit),actorID:guestEdit.family!.people[i].id,label:"Aporte")
        owner=try FamilySyncReplay.applying(a,revision:3,previous:owner.latest,creator:alias,currentIdentity:"icloud-owner",currentUserAlias:alias,to:owner)
        guest=try FamilySyncReplay.applying(a,revision:3,previous:guest.latest,creator:"icloud-owner",currentIdentity:"icloud-guest",currentUserAlias:alias,to:guest)
        owner=try FamilySyncReplay.applying(b,revision:4,previous:owner.latest,creator:"icloud-guest",currentIdentity:"icloud-owner",currentUserAlias:alias,to:owner)
        guest=try FamilySyncReplay.applying(b,revision:4,previous:guest.latest,creator:alias,currentIdentity:"icloud-guest",currentUserAlias:alias,to:guest)
        XCTAssertEqual(owner.rows,guest.rows)
        let synced=try FamilyLedger.portfolio(guest.rows)
        XCTAssertEqual(synced.total,250);XCTAssertNotNil(synced.wealthState.plan)
        XCTAssertEqual(synced.family?.people.first{$0.cloudUserID=="icloud-guest"}?.monthlyContribution,200)
        XCTAssertTrue(FamilySyncReplay.unconfirmed([a,b],cursor:guest).isEmpty)
    }
    func testBrokerMetadataSurvivesSharedReplayAndExplainsLegacyClientRejection()throws {
        var (p,_,_)=try initial()
        p.positions[0].brokerage=BrokerHolding(provider:.ubs,securityKey:"NYSE:ACN",market:"NYSE",lots:[.init(date:Date(timeIntervalSince1970:1700000000),origin:"ESPP",quantity:10,reportedCost:100,costCurrency:"USD")])
        let op=FamilyOperation(before:[:],after:try FamilyLedger.entities(p),actorID:"owner",label:"Carteira com dados da corretora")
        let cursor=try FamilySyncReplay.applying(op,revision:1,previous:nil,creator:"icloud-owner",currentIdentity:"icloud-guest",currentUserAlias:alias,to:.init())
        XCTAssertEqual(try FamilyLedger.portfolio(cursor.rows).positions[0].brokerage?.market,"NYSE")
        let row=cursor.rows.values.first{$0.kind == .position}!
        var legacy=try XCTUnwrap(JSONSerialization.jsonObject(with:row.payload) as? [String:Any]);legacy.removeValue(forKey:"brokerage")
        let legacyBytes=try JSONSerialization.data(withJSONObject:legacy,options:.sortedKeys)
        XCTAssertNotEqual(legacyBytes,row.payload) // Build 211's strict round-trip guard rejects this loss.
        let decoded=try JSONDecoder().decode(Position.self,from:legacyBytes)
        XCTAssertNil(decoded.brokerage) // Existing positions from 211 still load in the updated app.
    }
    func testInactiveKnownMemberIsNotMistakenForAnUnfinishedNewAdmission()throws {
        let (p,_,cursor)=try initial(),(joined,op)=try admission(p)
        let active=try FamilySyncReplay.applying(op,revision:2,previous:cursor.latest,creator:"icloud-guest",currentIdentity:"icloud-owner",currentUserAlias:alias,to:cursor)
        var inactive=joined;inactive.family?.people[1].inactive=true
        let removal=FamilyOperation(before:active.rows,after:try FamilyLedger.entities(inactive),actorID:"owner",label:"Desativar")
        let next=try FamilySyncReplay.applying(removal,revision:3,previous:active.latest,creator:"icloud-owner",currentIdentity:"icloud-guest",currentUserAlias:alias,to:active)
        XCTAssertTrue(next.containsMember("icloud-guest"));XCTAssertFalse(next.confirmsMember("icloud-guest"))
    }
    func testLegacyCursorIsReadableButRequiresNewReceiptReplay()throws {
        let (_,_,cursor)=try initial()
        var data=try XCTUnwrap(JSONSerialization.jsonObject(with:FamilyCodec.encode(cursor)) as? [String:Any]);data.removeValue(forKey:"verifiedOperations")
        let legacy=try JSONDecoder().decode(FamilySyncCursor.self,from:JSONSerialization.data(withJSONObject:data))
        XCTAssertNil(legacy.verifiedOperations);XCTAssertEqual(legacy.latest,cursor.latest)
    }
    func testSQLiteAckAndCursorPersistAtomicallyOrRemainPending()throws {
        let (p,_,cursor)=try initial(),(joined,op)=try admission(p)
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".sqlite")
        defer{try? FileManager.default.removeItem(at:url)}
        let db=try FamilyDatabase(url:url);try db.enqueue(op,portfolio:joined,workspace:"guest")
        let next=try FamilySyncReplay.applying(op,revision:2,previous:cursor.latest,creator:"icloud-guest",currentIdentity:"icloud-guest",currentUserAlias:alias,to:cursor)
        XCTAssertThrowsError(try db.transactionThrowing {
            try db.set(next,"cursor",in:"guest");try db.set([FamilyOperation](),"outbox",in:"guest");throw FamilySyncIssue.confirmation
        })
        XCTAssertEqual(try db.value([FamilyOperation].self,"outbox",in:"guest")?.count,1)
        XCTAssertNil(try db.value(FamilySyncCursor.self,"cursor",in:"guest"))
        try db.transactionThrowing {try db.set(next,"cursor",in:"guest");try db.set(FamilySyncReplay.unconfirmed([op],cursor:next),"outbox",in:"guest")}
        XCTAssertEqual(try db.value([FamilyOperation].self,"outbox",in:"guest")?.count,0)
        XCTAssertTrue(try db.value(FamilySyncCursor.self,"cursor",in:"guest")!.confirmsMember("icloud-guest"))
    }
    func testIdentityMismatchAndTamperedPayloadProduceSpecificDiagnostics()throws {
        let (p,_,cursor)=try initial(),(_,op)=try admission(p)
        var tampered=op;tampered.changes[0].key="wrong-key"
        XCTAssertThrowsError(try FamilySyncReplay.applying(tampered,revision:2,previous:cursor.latest,creator:"icloud-guest",currentIdentity:"icloud-guest",currentUserAlias:alias,to:cursor)) {XCTAssertEqual($0 as? FamilySyncIssue,.ledger)}
        XCTAssertTrue(FamilySyncIssue.confirmation.localizedDescription.contains("FAM-106"))
    }
}
