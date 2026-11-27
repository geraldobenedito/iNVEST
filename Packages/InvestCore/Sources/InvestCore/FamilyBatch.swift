import Foundation
public struct FamilyBatch: Codable, Identifiable, Sendable {
    public var id:String
    public var name:String
    public var ownerID:String
    public var date:Date
    public var changes:[FamilyMutation]
    public var observed:[String]
    public var undone=false
    public static func reprocessedID(_ fingerprint: String, version: Int) -> String {
        fingerprint + "-parser-" + String(version)
    }
    public init(id:String,name:String,ownerID:String,changes:[FamilyMutation],observed:[String]) {
        self.id=id;self.name=name;self.ownerID=ownerID;self.changes=changes;self.observed=observed;date=Date()
    }
}
public enum FamilyUndo {
    public static func preview(_ id:String,in p:Portfolio) throws -> Portfolio {
        guard let batch=p.familyBatches?.first(where:{$0.id==id && !$0.undone}) else{throw JournalError.unavailable}
        var rows=try FamilyLedger.entities(p)
        let other=(p.familyBatches ?? []).filter{!$0.undone && $0.id != id}
        let retained=Set(other.flatMap(\.observed))
        var conflicts:[String]=[]
        for change in batch.changes {
            if change.before==nil && retained.contains(change.key) {continue}
            if change.before==nil,change.key.hasPrefix("ownership:"),retained.contains(String(change.key.dropFirst("ownership:".count))) {continue}
            if rows[change.key] == change.after {
                rows[change.key] = change.before
                continue
            }
            guard let current = rows[change.key], let expected = change.after,
                  current.kind == .position, expected.kind == .position else {
                conflicts.append(change.key)
                continue
            }
            let decoder = JSONDecoder()
            let quoted = try decoder.decode(Position.self, from: current.payload)
            var baseline = quoted
            let imported = try decoder.decode(Position.self, from: expected.payload)
            baseline.appliedQuote = imported.appliedQuote
            guard baseline == imported else {
                conflicts.append(change.key)
                continue
            }
            if var previous = change.before {
                var position = try decoder.decode(Position.self, from: previous.payload)
                position.retainNewerQuote(from: quoted)
                previous.payload = try FamilyCodec.encode(position)
                rows[change.key] = previous
            } else {
                rows.removeValue(forKey: change.key)
            }
        }
        guard conflicts.isEmpty else{throw FamilyError.conflict(conflicts)}
        let created=Set((p.familyBatches ?? []).flatMap{$0.changes.filter{$0.before==nil && $0.after?.kind == .movement}.map(\.key)})
        let orphans=Set(batch.observed).intersection(created).subtracting(retained)
        let removed=orphans.union(batch.changes.filter{$0.before==nil && $0.after?.kind == .movement && !retained.contains($0.key)}.map(\.key))
        guard !p.wealthState.costEvents.contains(where:{event in event.sourceID.map{removed.contains("movement:"+$0)} ?? false}) else{throw JournalError.conflict}
        for key in orphans {
            if let current=rows[key],let expected=(p.familyBatches ?? []).reversed().flatMap(\.changes).first(where:{$0.key==key})?.after,current != expected {throw FamilyError.conflict([key])}
            rows.removeValue(forKey:key);rows.removeValue(forKey:"ownership:"+key)
        }
        var next=try FamilyLedger.portfolio(rows)
        var batches=p.familyBatches ?? [];batches[batches.firstIndex(where:{$0.id==id && !$0.undone})!].undone=true
        next.familyBatches=batches
        return next
    }
}
