import Foundation
import CryptoKit

public struct FamilyPerson: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var cloudUserID: String
    public var birthDate: Date?
    public var targetAge = 60
    public var finalAge = 100
    public var monthlyContribution: Decimal = 0
    public var householdSupport: Decimal = 0
    public var participatesInPlan = true
    public var inactive = false
    public init(id: String = UUID().uuidString, name: String, cloudUserID: String) {
        self.id=id; self.name=name; self.cloudUserID=cloudUserID
    }
}
public struct FamilyCash:Codable,Identifiable,Sendable {
    public var personID:String
    public var amount:Decimal
    public var confirmedAt:Date
    public var id:String {personID}
    public init(personID:String,amount:Decimal,confirmedAt:Date) {self.personID=personID;self.amount=amount;self.confirmedAt=confirmedAt}
}
public struct FamilyShare: Codable, Equatable, Identifiable, Sendable {
    public var personID: String
    public var percent: Decimal
    public var id: String {personID}
    public init(_ personID: String, _ percent: Decimal) {self.personID=personID;self.percent=percent}
}
public struct FamilyMetadata: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var principalID: String
    public var people: [FamilyPerson]
    public var assignments: [String: [FamilyShare]] = [:]
    public init(id: String = UUID().uuidString, name: String, principal: FamilyPerson) {
        self.id=id;self.name=name;self.principalID=principal.id;self.people=[principal]
    }
    public func validate() throws {
        guard !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
              people.filter({!$0.inactive}).count <= 6,
              people.allSatisfy({!$0.id.isEmpty && !$0.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && !$0.cloudUserID.isEmpty}),
              Set(people.map(\.id)).count == people.count,
              Set(people.map(\.cloudUserID)).count == people.count,
              people.contains(where:{$0.id==principalID && !$0.inactive}) else {throw FamilyError.invalidMembership}
        let ids=Set(people.map(\.id))
        for (key,shares) in assignments {
            if ["movement:","costEvent:","imported:","order:"].contains(where:{key.hasPrefix($0)}),shares.count != 1 {throw FamilyError.invalidAllocation}
            guard !shares.isEmpty,Set(shares.map(\.personID)).count==shares.count,
                  shares.allSatisfy({ids.contains($0.personID) && $0.percent>0 && $0.percent<=100}),
                  shares.map(\.percent).reduce(0,+)==100 else {throw FamilyError.invalidAllocation}
        }
    }
}
public enum FamilyError: LocalizedError {
    case invalidMembership, invalidAllocation, missingOwner, conflict([String]), corruptOperation, invalidIdentity
    public var errorDescription: String? {switch self {
    case .invalidMembership: "Confira os integrantes. A família permite até seis adultos com identidades distintas."
    case .invalidAllocation: "As participações precisam somar 100% do valor declarado, sem integrantes repetidos."
    case .missingOwner: "Confirme o titular deste registro antes de compartilhar."
    case .conflict(let keys): "Há alterações concorrentes em \(keys.count) registros. Compare as versões antes de continuar."
    case .corruptOperation: "A operação recebida está incompleta ou inválida. A última carteira válida foi preservada."
    case .invalidIdentity: "Este espaço pertence a outra conta iCloud. Reconecte a conta correta."
    }}
}
public enum FamilyScope: Hashable, Sendable {case family, person(String)}
public enum FamilyEntityKind: String, Codable, Sendable {
    case position, movement, order, history, imported, property, liability, entry, costEvent, plan, targets, settings, family, ownership, batch, cash, person, assetPolicy, receiptPolicy, incomeCoverage, capitalFlow, planBaseline
}
public struct FamilyEntity: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var kind: FamilyEntityKind
    public var payload: Data
    public init<T: Encodable>(_ kind: FamilyEntityKind, _ id: String, _ value: T) throws {
        self.kind=kind;self.id=kind.rawValue+":"+id;self.payload=try FamilyCodec.encode(value)
    }
}
public enum FamilyCodec {
    public static func encode<T: Encodable>(_ value:T) throws -> Data {let e=JSONEncoder();e.outputFormatting=[.sortedKeys];return try e.encode(value)}
    public static func hash(_ data:Data)->String {SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()}
}
private struct FamilySettings: Codable {var watchlist:[String];var cash:Decimal?;var confirmed:Date?}
public enum FamilyLedger {
    public static func entities(_ portfolio:Portfolio) throws -> [String:FamilyEntity] {
        var rows:[FamilyEntity]=[]
        for p in portfolio.positions {rows.append(try .init(.position,p.id,p))}
        for p in portfolio.movements {rows.append(try .init(.movement,p.id,p))}
        for p in portfolio.orders {rows.append(try .init(.order,p.id.uuidString,p))}
        for p in portfolio.history {rows.append(try .init(.history,p.id.uuidString,p))}
        for p in portfolio.imports {rows.append(try .init(.imported,p.id,p))}
        for cash in portfolio.familyCash ?? [] {rows.append(try .init(.cash,cash.personID,cash))}
        for batch in portfolio.familyBatches ?? [] {rows.append(try .init(.batch,batch.id,batch))}
        let journey=portfolio.journeyState
        for item in journey.assets {rows.append(try .init(.assetPolicy,item.id,item))}
        for item in journey.receipts {rows.append(try .init(.receiptPolicy,item.id,item))}
        for item in journey.coverage {rows.append(try .init(.incomeCoverage,item.id,item))}
        for item in journey.contributions {rows.append(try .init(.capitalFlow,item.id,item))}
        for item in journey.baselines {rows.append(try .init(.planBaseline,item.id,item))}
        let w=portfolio.wealthState
        for p in w.properties {rows.append(try .init(.property,p.id.uuidString,p))}
        for p in w.liabilities {rows.append(try .init(.liability,p.id.uuidString,p))}
        for p in w.entries {rows.append(try .init(.entry,p.id.uuidString,p))}
        for p in w.costEvents {rows.append(try .init(.costEvent,p.id.uuidString,p))}
        if let plan=w.plan {rows.append(try .init(.plan,"family",plan))}
        rows.append(try .init(.targets,"family",portfolio.targets))
        rows.append(try .init(.settings,"family",FamilySettings(watchlist:portfolio.watchlist,cash:portfolio.family == nil ? portfolio.availableCash:nil,confirmed:portfolio.family == nil ? portfolio.cashConfirmedAt:nil)))
        if var family=portfolio.family {
            for person in family.people {rows.append(try .init(.person,person.id,person))}
            family.people=[]
            for (key,shares) in family.assignments {rows.append(try .init(.ownership,key,shares))}
            family.assignments=[:];rows.append(try .init(.family,"metadata",family))
        }
        guard Set(rows.map(\.id)).count==rows.count else {throw FamilyError.corruptOperation}
        return Dictionary(uniqueKeysWithValues:rows.map{($0.id,$0)})
    }
    public static func portfolio(_ rows:[String:FamilyEntity]) throws -> Portfolio {
        var p=Portfolio(); var w=WealthState();let d=JSONDecoder();var assignments:[String:[FamilyShare]]=[:];var people:[FamilyPerson]=[]
        for row in rows.values.sorted(by:{$0.id<$1.id}) {
            switch row.kind {
            case .assetPolicy:p.journeyState.assets.append(try d.decode(AssetPolicy.self,from:row.payload))
            case .receiptPolicy:p.journeyState.receipts.append(try d.decode(ReceiptPolicy.self,from:row.payload))
            case .incomeCoverage:p.journeyState.coverage.append(try d.decode(IncomeCoverage.self,from:row.payload))
            case .capitalFlow:p.journeyState.contributions.append(try d.decode(CapitalFlow.self,from:row.payload))
            case .planBaseline:p.journeyState.baselines.append(try d.decode(PlanBaseline.self,from:row.payload))
            case .position:p.positions.append(try d.decode(Position.self,from:row.payload))
            case .movement:p.movements.append(try d.decode(Movement.self,from:row.payload))
            case .order:p.orders.append(try d.decode(PlannedOrder.self,from:row.payload))
            case .history:p.history.append(try d.decode(ValuationSnapshot.self,from:row.payload))
            case .imported:p.imports.append(try d.decode(ImportRecord.self,from:row.payload))
            case .property:w.properties.append(try d.decode(PropertyAsset.self,from:row.payload))
            case .liability:w.liabilities.append(try d.decode(Liability.self,from:row.payload))
            case .entry:w.entries.append(try d.decode(CashEntry.self,from:row.payload))
            case .costEvent:w.costEvents.append(try d.decode(CostEvent.self,from:row.payload))
            case .plan:w.plan=try d.decode(LifePlan.self,from:row.payload)
            case .targets:p.targets=try d.decode([AllocationTarget].self,from:row.payload)
            case .settings:let s=try d.decode(FamilySettings.self,from:row.payload);p.watchlist=s.watchlist;p.availableCash=s.cash;p.cashConfirmedAt=s.confirmed
            case .person:people.append(try d.decode(FamilyPerson.self,from:row.payload))
            case .cash:if p.familyCash==nil {p.familyCash=[]};p.familyCash!.append(try d.decode(FamilyCash.self,from:row.payload))
            case .batch:if p.familyBatches==nil {p.familyBatches=[]};p.familyBatches!.append(try d.decode(FamilyBatch.self,from:row.payload))
            case .family:p.family=try d.decode(FamilyMetadata.self,from:row.payload)
            case .ownership:assignments[String(row.id.dropFirst("ownership:".count))]=try d.decode([FamilyShare].self,from:row.payload)
            }
        }
        p.wealthState=w
        p.family?.assignments=assignments
        if let principal=p.family?.principalID {
            p.family?.people=people.sorted {a,b in
                if a.id==principal {return true};if b.id==principal {return false}
                return a.name==b.name ? a.id<b.id:a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
        }
        try p.journeyState.validate(family:p.family)
        try p.family?.validate()
        if let family=p.family {
            guard (p.familyCash ?? []).allSatisfy({cash in cash.amount>=0 && family.people.contains{$0.id==cash.personID}}) else{throw FamilyError.invalidAllocation}
            guard p.positions.allSatisfy({$0.quantity>0 && ($0.marketValue ?? 0)>=0 && ($0.costBasis ?? 0)>=0}),w.properties.allSatisfy({$0.value>=0 && $0.ownership>0 && $0.ownership<=100}),w.liabilities.allSatisfy({$0.balance>=0}) else{throw FamilyError.invalidAllocation}
        }
        return p
    }
    public static func projection(_ p:Portfolio, personID:String?) -> Portfolio {
        guard let family=p.family else {return p}
        let active=Set(family.people.filter{!$0.inactive}.map(\.id))
        func fraction(_ kind:FamilyEntityKind,_ id:String)->Decimal {
            (family.assignments[kind.rawValue+":"+id] ?? []).filter { personID == nil ? active.contains($0.personID) : $0.personID==personID }.map(\.percent).reduce(0,+)/100
        }
        var out=p
        out.positions=p.positions.compactMap { value in var v=value;let f=fraction(.position,v.id);guard f>0 else{return nil};v.quantity *= f;v.marketValue=v.marketValue.map{$0*f};v.costBasis=v.costBasis.map{$0*f};v.loanedQuantity=v.loanedQuantity.map{$0*f};return v }
        out.movements=p.movements.compactMap { value in var v=value;let f=fraction(.movement,v.id);guard f>0 else{return nil};v.quantity *= f;v.amount=v.amount.map{$0*f};return v }
        out.orders=p.orders.compactMap { value in var v=value;let f=fraction(.order,v.id.uuidString);guard f>0 else{return nil};v.quantity *= f;return v }
        // Only compare complete same-day coverage. Never add snapshots from different dates.
        let expected:Set<String> = personID.map{Set([$0])} ?? Set(p.positions.flatMap{family.assignments["position:"+$0.id] ?? []}.map(\.personID)).intersection(active)
        let grouped=Dictionary(grouping:p.history,by:{MarketClient.brazilCalendar.startOfDay(for:$0.date)})
        out.history=grouped.values.compactMap { snapshots in
            var selected:[String:ValuationSnapshot]=[:]
            for snapshot in snapshots.sorted(by:{$0.date<$1.date}) {
                for share in family.assignments["history:"+snapshot.id.uuidString] ?? [] where expected.contains(share.personID) {selected[share.personID]=snapshot}
            }
            guard !expected.isEmpty,Set(selected.keys)==expected, var point=selected.sorted(by:{$0.key<$1.key}).first?.value else{return nil}
            point.total=selected.reduce(0) { sum,pair in
                let percent=(family.assignments["history:"+pair.value.id.uuidString] ?? []).first{$0.personID==pair.key}?.percent ?? 0
                return sum+pair.value.total*percent/100
            }
            point.source=personID == nil ? "Família · bases na mesma data":"Base do titular"
            return point
        }.sorted{$0.date<$1.date}
        out.imports=p.imports.filter{fraction(.imported,$0.id)>0}
        var w=p.wealthState
        w.properties=w.properties.compactMap { value in var v=value;let f=fraction(.property,v.id.uuidString);guard f>0 else{return nil};v.ownership *= f;return v }
        w.liabilities=w.liabilities.compactMap { value in var v=value;let f=fraction(.liability,v.id.uuidString);guard f>0 else{return nil};v.balance *= f;return v }
        w.entries=w.entries.compactMap { value in var v=value;let f=fraction(.entry,v.id.uuidString);guard f>0 else{return nil};v.amount *= f;return v }
        w.costEvents=w.costEvents.compactMap { value in var v=value;let f=fraction(.costEvent,v.id.uuidString);guard f>0 else{return nil};v.quantity *= f;v.amount *= f;v.fees *= f;return v }
        w.journal=[];out.wealthState=w
        // Unknown cash for any selected person keeps the aggregate unknown.
        let selected=personID.map{Set([$0])} ?? active
        out.journeyState.contributions=p.journeyState.contributions.filter{$0.ownerID.map{selected.contains($0)} ?? false}
        out.journeyState.coverage=p.journeyState.coverage.filter{$0.ownerID.map{selected.contains($0)} ?? false}
        out.familyCash=(p.familyCash ?? []).filter{selected.contains($0.personID)}
        if !selected.isEmpty,Set((out.familyCash ?? []).map(\.personID))==selected {
            out.availableCash=out.familyCash!.map(\.amount).reduce(0,+)
            out.cashConfirmedAt=out.familyCash!.map(\.confirmedAt).min()
        }else{out.availableCash=nil;out.cashConfirmedAt=nil}
        return out
    }
    public static func recovery(_ p:Portfolio, personID:String)->Portfolio {
        var recovered=projection(p,personID:personID)
        recovered.imports = recovered.imports.map { record in
            var record = record
            if var mark = record.wealthMilestone, let balance = mark.members[personID] {
                mark.individual = balance
                mark.family = nil
                mark.members = [:]
                record.wealthMilestone = mark
            } else { record.wealthMilestone = nil }
            return record
        }
        recovered.family=nil;recovered.familyBatches=nil;recovered.familyCash=nil;var w=recovered.wealthState;w.plan=nil;w.journal=[];let propertyIDs=Set(w.properties.map(\.id))
        w.liabilities=w.liabilities.map{ var item=$0;if let id=item.propertyID,!propertyIDs.contains(id) {item.propertyID=nil};return item }
        w.entries=w.entries.map{var item=$0;if let id=item.propertyID,!propertyIDs.contains(id) {item.propertyID=nil};return item}
        recovered.wealthState=w
        let keys=Set(recovered.positions.map{"position:"+$0.id}+w.properties.map{"property:"+$0.id.uuidString}+["cash:"+personID])
        recovered.journeyState.assets=recovered.journeyState.assets.filter{keys.contains($0.id)}.map{var v=$0;if v.id=="cash:"+personID {v.id="cash:solo"};return v}
        let receiptKeys=Set(recovered.movements.map{"movement:"+$0.id}+w.entries.map{"entry:"+$0.id.uuidString})
        recovered.journeyState.receipts=recovered.journeyState.receipts.filter{receiptKeys.contains($0.id)}
        recovered.journeyState.contributions=recovered.journeyState.contributions.map{var v=$0;v.ownerID=nil;return v}
        recovered.journeyState.coverage=[] // Ownership-scaled amounts require a fresh coverage confirmation.
        recovered.journeyState.baselines=[]
        recovered.targets=AllocationTarget.balanced;recovered.history.sort{$0.date<$1.date}
        return recovered
    }
    public static func assignUnowned(_ p:inout Portfolio,to personID:String) throws {
        guard var family=p.family else{return}
        for row in try entities(p).values where ownedKinds.contains(row.kind) && family.assignments[row.id]==nil {family.assignments[row.id]=[.init(personID,100)]}
        p.family=family;try family.validate()
    }
    public static let ownedKinds:Set<FamilyEntityKind>=[.position,.movement,.order,.history,.imported,.property,.liability,.entry,.costEvent]
}
public struct FamilyMutation: Codable, Equatable, Sendable {
    public var key:String
    public var before:FamilyEntity?
    public var after:FamilyEntity?
}
public struct FamilyOperation: Codable, Identifiable, Sendable {
    public var id:String
    public var actorID:String
    public var date:Date
    public var label:String
    public var changes:[FamilyMutation]
    public init(before:[String:FamilyEntity],after:[String:FamilyEntity],actorID:String,label:String) {
        id=UUID().uuidString;self.actorID=actorID;date=Date();self.label=label
        changes=Set(before.keys).union(after.keys).sorted().compactMap { key in before[key] == after[key] ? nil : .init(key:key,before:before[key],after:after[key]) }
    }
    public func applying(to rows:[String:FamilyEntity],overwriteConflicts:Bool=false) throws -> [String:FamilyEntity] {
        guard !id.isEmpty,Set(changes.map(\.key)).count==changes.count,changes.allSatisfy({($0.after?.id == $0.key || $0.after == nil) && ($0.before?.id == $0.key || $0.before == nil)}) else {throw FamilyError.corruptOperation}
        let conflicts=changes.filter{rows[$0.key] != $0.before && rows[$0.key] != $0.after}.map(\.key)
        guard conflicts.isEmpty || overwriteConflicts else {throw FamilyError.conflict(conflicts)}
        var next=rows;for c in changes {next[c.key]=c.after}
        let portfolio=try FamilyLedger.portfolio(next)
        guard try FamilyLedger.entities(portfolio)==next else{throw FamilyError.corruptOperation}
        if let family=portfolio.family {
            for row in next.values where FamilyLedger.ownedKinds.contains(row.kind) {
                guard family.assignments[row.id] != nil else{throw FamilyError.missingOwner}
            }
        }
        return next
    }
    public func rebased(on rows:[String:FamilyEntity])->Self {var copy=self;copy.changes=changes.map{.init(key:$0.key,before:rows[$0.key],after:$0.after)};return copy}
}
