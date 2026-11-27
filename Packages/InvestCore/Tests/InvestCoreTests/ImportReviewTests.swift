import XCTest
@testable import InvestCore

final class ImportReviewTests:XCTestCase {
    let date=B3Importer.parseDate("26/11/2026")!
    func position(_ id:String,_ symbol:String="TEST3",account:String?="account-a",bank:String="XP Investimentos",value:Decimal=100)->Position {
        var p=Position(id:id,symbol:symbol,name:symbol,institution:bank,assetClass:.brazilStocks,quantity:10,marketValue:value,asOf:date)
        p.brokerage=BrokerHolding(provider:.xp,accountKey:account,securityKey:symbol)
        return p
    }
    func preview(_ positions:[Position],hash:String="review")->ImportPreview {
        var p=ImportPreview(fingerprint:hash,filename:"XP fictício.xlsx",positions:positions,movements:[],warnings:[],sheets:["Posição"],asOf:date,isPosition:true)
        p.provider = .xp;p.mergesPositions=true;p.requiresReconciliation=true;return p
    }
    func testB3ToXPListedUniqueWithoutAccountNeedsNoChoiceAndPreservesLinks()throws {
        var old=position("b3",account:nil,bank:"XP INVESTIMENTOS CCTVM S/A");old.costBasis=70;old.brokerage=nil
        var portfolio=Portfolio();portfolio.positions=[old]
        let review=ImportReviewEngine.prepare(preview([position("xp",value:120)]),canonical:portfolio)
        XCTAssertEqual(review.groups[.updated]?.count,1);XCTAssertNil(review.groups[.attention])
        let next=try ImportJournal.apply(review.selection(),to:portfolio)
        XCTAssertEqual(next.positions.count,1);XCTAssertEqual(next.positions[0].id,old.id);XCTAssertEqual(next.positions[0].costBasis,70)
        XCTAssertEqual(next.positions[0].marketValue,120)
    }
    func testNewUpdatesAndAbsentAreGroupedAndRemovalIsExplicitReversible()throws {
        var base=Portfolio();let first=position("old"),absent=position("gone","OLD3"),other=position("ubs","ACN",bank:"UBS")
        base.positions=[first,absent,other]
        let review=ImportReviewEngine.prepare(preview([position("incoming",value:120),position("new","NEW3")]),canonical:base)
        XCTAssertEqual(review.groups[.updated]?.count,1);XCTAssertEqual(review.groups[.new]?.count,1);XCTAssertEqual(review.groups[.absent]?.map(\.id),[absent.id])
        let kept=try ImportJournal.apply(review.selection(),to:base);XCTAssertEqual(kept.positions.count,4)
        let removed=try ImportJournal.apply(review.selection(removeAbsent:true),to:base)
        XCTAssertEqual(removed.positions.count,3);XCTAssertFalse(removed.positions.contains{$0.id==absent.id});XCTAssertTrue(removed.positions.contains{$0.id==other.id})
        XCTAssertEqual(try ImportJournal.undo(removed.wealthState.journal.last!.id,in:removed).positions.sorted{$0.id<$1.id},base.positions.sorted{$0.id<$1.id})
        XCTAssertEqual(try ImportJournal.apply(review.selection(removeAbsent:true),to:removed).wealthState.journal.count,1)
    }
    func testAmbiguousRowsAreSkippedWithoutBlockingOtherItemsOrDeletingCandidates()throws {
        var base=Portfolio();base.positions=[position("one"),position("two")]
        let review=ImportReviewEngine.prepare(preview([position("incoming"),position("new","NEW3")]),canonical:base)
        XCTAssertEqual(review.groups[.attention]?.count,1);XCTAssertNil(review.groups[.absent])
        let next=try ImportJournal.apply(review.selection(removeAbsent:true),to:base)
        XCTAssertEqual(next.positions.count,3);XCTAssertTrue(next.positions.contains{$0.id=="one"});XCTAssertFalse(next.positions.contains{$0.id=="incoming"})
        let resolved=try review.selection(choices:["incoming":"one"]);XCTAssertEqual(resolved.positions.first{$0.symbol=="TEST3"}?.id,"one")
    }
    func testKnownDifferentAccountsAddSeparatelyAndNeverRemoveOtherAccounts()throws {
        var base=Portfolio();base.positions=[position("old",account:"other-account")]
        let review=ImportReviewEngine.prepare(preview([position("new")]),canonical:base)
        XCTAssertEqual(review.groups[.new]?.count,1);XCTAssertNil(review.groups[.absent]);XCTAssertNil(review.groups[.attention])
        XCTAssertEqual(try ImportJournal.apply(review.selection(removeAbsent:true),to:base).positions.count,2)
    }
    func testUnknownAccountPartialFilesAndNewerPositionsNeverBecomeRemovals()throws {
        var base=Portfolio();base.positions=[position("unknown","OLD3",account:nil),position("newer","NEXT3")]
        base.positions[1].asOf=date.addingTimeInterval(86400)
        let review=ImportReviewEngine.prepare(preview([position("new")]),canonical:base)
        XCTAssertNil(review.groups[.absent])
        base.positions=[position("old","OLD3")];var partial=preview([position("new")]);partial.warnings=["Ativo: quantidade inválida; linha não importada."]
        XCTAssertNil(ImportReviewEngine.prepare(partial,canonical:base).groups[.absent])
        partial.warnings=["Linha 7: valor negativo exige revisão."]
        XCTAssertNil(ImportReviewEngine.prepare(partial,canonical:base).groups[.absent])
        var malicious=try ImportReconciliation.resolve(preview([]),in:base);malicious.asOf=date.addingTimeInterval(-86400);malicious.removedPositionIDs=["old"]
        XCTAssertThrowsError(try ImportJournal.apply(malicious,to:base))
    }
    func testPrivateIssuesAndMultipleIncomingTargetsNeverAutoMerge()throws {
        var old=position("private");old.assetClass = .fixedIncome;old.symbol="CDB-ISSUE-1";old.brokerage=nil
        var incoming=old;incoming.id="incoming";incoming.symbol="CDB BANCO";incoming.brokerage?.securityKey=incoming.symbol
        var base=Portfolio();base.positions=[old]
        XCTAssertEqual(ImportReviewEngine.prepare(preview([incoming]),canonical:base).groups[.attention]?.count,1)
        base.positions=[position("old")]
        let review=ImportReviewEngine.prepare(preview([position("a"),position("b")]),canonical:base)
        XCTAssertEqual(review.groups[.attention]?.count,2);XCTAssertNil(review.groups[.updated]);XCTAssertNil(review.groups[.absent])
    }
    func testOtherMarketAndOtherCustodianNeverAutoMatch() {
        var base=Portfolio();base.positions=[position("old")]
        var incoming=position("new");incoming.brokerage?.market="NYSE"
        XCTAssertEqual(ImportReviewEngine.prepare(preview([incoming]),canonical:base).groups[.new]?.count,1)
        incoming=position("new",bank:"Outro Banco")
        XCTAssertEqual(ImportReviewEngine.prepare(preview([incoming]),canonical:base).groups[.new]?.count,1)
    }
    func testTreasuryTypeAndMaturityAutoMatchWithoutConfusingPrincipalWithCoupon() {
        var old=position("old","NTN-B PRINCIPAL",account:nil);old.assetClass = .fixedIncome;old.maturity=date
        var base=Portfolio();base.positions=[old]
        var incoming=old;incoming.id="new"
        XCTAssertEqual(ImportReviewEngine.prepare(preview([incoming]),canonical:base).groups[.updated]?.count,1)
        incoming.symbol="NTN-B";incoming.name="Tesouro IPCA+ com juros semestrais"
        XCTAssertNil(ImportReviewEngine.prepare(preview([incoming]),canonical:base).groups[.updated])
        incoming=old;incoming.id="different-maturity";incoming.maturity=date.addingTimeInterval(86400)
        XCTAssertNil(ImportReviewEngine.prepare(preview([incoming]),canonical:base).groups[.updated])
    }
    func testSeparatePrivateApplicationsWithSameNameKeepTheirIssueIdentity() {
        var old=position("old","CDB BANCO");old.assetClass = .fixedIncome;old.brokerage?.securityKey="cdb|2028|aplicacao-1"
        var incoming=old;incoming.id="new";incoming.brokerage?.securityKey="cdb|2028|aplicacao-2"
        var base=Portfolio();base.positions=[old]
        let plan=ImportReviewEngine.prepare(preview([incoming]),canonical:base)
        XCTAssertNil(plan.groups[.updated]);XCTAssertEqual(plan.groups[.new]?.count,1)
        XCTAssertEqual(try plan.selection().positions.first?.id,"new")
    }
    func family()->Portfolio {
        var base=Portfolio();let a=FamilyPerson(id:"a",name:"Ana",cloudUserID:"a"),b=FamilyPerson(id:"b",name:"Bruno",cloudUserID:"b")
        base.family=FamilyMetadata(id:"family",name:"Casa",principal:a);base.family?.people.append(b)
        base.positions=[position("owner-a-current"),position("owner-a-gone","OLD3"),position("owner-b-current"),position("owner-a-joint","JOIN3")]
        for p in base.positions {base.family?.assignments["position:"+p.id]=[.init(p.id.hasPrefix("owner-b") ? "b":"a",100)]}
        base.family?.assignments["position:owner-a-joint"]=[.init("a",40),.init("b",60)]
        return base
    }
    func testFamilyScopeBulkRemovalAndUndoPreserveOtherAdultAndJointAbsent()throws {
        let base=family(),review=ImportReviewEngine.prepare(preview([position("incoming",value:150)]),canonical:base,ownerID:"a")
        XCTAssertEqual(review.groups[.updated]?.count,1);XCTAssertEqual(review.groups[.absent]?.count,2)
        let selection=try review.selection(removeAbsent:true)
        XCTAssertEqual(selection.removedPositionIDs,["owner-a-gone"])
        let next=try FamilyImport.apply(selection,to:base,personID:"a")
        XCTAssertEqual(next.positions.count,3);XCTAssertEqual(next.positions.first{$0.id=="owner-b-current"},base.positions[2]);XCTAssertEqual(next.positions.first{$0.id=="owner-a-joint"},base.positions[3])
        let undo=try FamilyUndo.preview("owner-a-review",in:next)
        XCTAssertEqual(undo.positions.sorted{$0.id<$1.id},base.positions.sorted{$0.id<$1.id})
    }
    func testJointUpdatesUseOneBatchConfirmationAndWholeValue()throws {
        let base=family(),review=ImportReviewEngine.prepare(preview([position("incoming","JOIN3",value:300)]),canonical:base,ownerID:"a")
        XCTAssertThrowsError(try review.selection())
        let next=try FamilyImport.apply(review.selection(confirmJoint:true),to:base,personID:"a")
        XCTAssertEqual(next.positions.first{$0.id=="owner-a-joint"}?.marketValue,300)
        XCTAssertEqual(FamilyLedger.projection(next,personID:"a").positions.first{$0.id=="owner-a-joint"}?.marketValue,120)
    }
    func testCachedSelectionKeepsOriginalSuggestedTargetsWhenGroupExcluded()throws {
        var base=Portfolio();base.positions=[position("old")]
        let review=ImportReviewEngine.prepare(preview([position("incoming"),position("new","NEW3")]),canonical:base)
        let onlyNew=try review.selection(excluded:["incoming"])
        XCTAssertEqual(onlyNew.positions.map(\.id),["new"])
        XCTAssertEqual(try review.selection().positions.first{$0.symbol=="TEST3"}?.id,"old")
    }
    func testPreparedReviewPerformanceAgainstRepeatedRowAnalysis()throws {
        var base=family();let count=54
        base.positions=(0..<count).map{position("owner-a-\($0)",String(format:"T%03d3",$0))}
        for p in base.positions {base.family?.assignments["position:"+p.id]=[.init("a",100)]}
        let file=preview((0..<count).map{position("incoming-\($0)",String(format:"T%03d3",$0),value:120)})
        let start=Date();for _ in 0..<count {_ = ImportReconciliation.matches(FamilyImport.scoped(file,to:"a"),in:FamilyLedger.projection(base,personID:"a"))}
        let repeated=Date().timeIntervalSince(start)*1000
        let once=Date();let plan=ImportReviewEngine.prepare(file,canonical:base,ownerID:"a");let prepared=Date().timeIntervalSince(once)*1000
        let interactions=Date();for _ in 0..<100 {_ = try plan.selection(excluded:["owner-a-incoming-0"])}
        print(String(format:"IMPORT_REVIEW_METRICS repeated_54_rows_ms=%.2f prepared_once_ms=%.2f cached_selection_avg_ms=%.3f",repeated,prepared,Date().timeIntervalSince(interactions)*10))
        XCTAssertEqual(plan.groups[.updated]?.count,count)
    }
}
