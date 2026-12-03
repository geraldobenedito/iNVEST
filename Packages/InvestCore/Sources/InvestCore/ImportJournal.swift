import Foundation
public struct FinancialState: Codable, Sendable {
    var positions: [Position]
    var movements: [Movement]
    var history: [ValuationSnapshot]
    var imports: [ImportRecord]
    init(_ p: Portfolio) { positions=p.positions; movements=p.movements; history=p.history; imports=p.imports }
}
public struct ImportChange: Codable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var date: Date
    public var undone = false
    public var afterImportID: String { after.imports.last?.id ?? "" }
    public var observedMovements: [String]
    var before: FinancialState
    var after: FinancialState
}
public enum JournalError: LocalizedError {
    case unavailable, conflict
    public var errorDescription: String? { switch self {
    case .unavailable: "Esta importação não tem registro reversível. Um backup anterior pode ser restaurado separadamente."
    case .conflict: "Há modificações posteriores nos mesmos registros. Sua carteira foi preservada. Reverta primeiro a importação posterior ou revise os registros conflitantes."
    } }
}
public enum ImportJournal {
    private static func same<T: Encodable>(_ a: T, _ b: T) throws -> Bool {
        let encoder=JSONEncoder(); encoder.outputFormatting = .sortedKeys
        return try encoder.encode(a) == encoder.encode(b)
    }
    public static func apply(_ preview: ImportPreview, to p: Portfolio) throws -> Portfolio {
        let before=FinancialState(p)
        var next=try B3Importer.applying(preview,to:p)
        guard try !same(before,FinancialState(next)) else { return p }
        PortfolioTimeline.captureImport(preview, before: p, after: &next)
        var state=next.wealthState
        state.journal.append(.init(id: UUID().uuidString, name: preview.filename, date: Date(), observedMovements: preview.movements.map(\.id), before: before, after: FinancialState(next)))
        next.wealthState=state; return next
    }
    private static func revert<T: Codable & Identifiable>(_ current: [T], before: [T], after: [T], retain: Set<T.ID> = [], matches: (T?, T?) throws -> Bool = same) throws -> [T] where T.ID: Hashable {
        let b=Dictionary(uniqueKeysWithValues:before.map { ($0.id,$0) }), a=Dictionary(uniqueKeysWithValues:after.map { ($0.id,$0) })
        var values=Dictionary(uniqueKeysWithValues:current.map { ($0.id,$0) })
        for id in Set(b.keys).union(a.keys) {
            if try same(b[id],a[id]) { continue }
            if b[id] == nil && retain.contains(id) { continue }
            guard try matches(values[id],a[id]) else { throw JournalError.conflict }
            values[id]=b[id]
        }
        let order=current.map(\.id)+before.map(\.id).filter { values[$0] != nil && !current.map(\.id).contains($0) }
        return order.compactMap { values[$0] }
    }
    public static func undo(_ id: String, in p: Portfolio) throws -> Portfolio {
        var next=p; var state=p.wealthState
        guard let i=state.journal.firstIndex(where: { $0.id == id && !$0.undone }) else { throw JournalError.unavailable }
        let change=state.journal[i]
        let retained=Set(state.journal.filter { !$0.undone && $0.id != id }.flatMap(\.observedMovements))
        let removedIDs=Set(change.after.movements.map(\.id)).subtracting(change.before.movements.map(\.id)).subtracting(retained)
        guard !state.costEvents.contains(where: { $0.sourceID.map(removedIDs.contains) ?? false }) else { throw JournalError.conflict }
        next.positions=try revert(p.positions,before:change.before.positions,after:change.after.positions) { current, expected in
            var current = current
            current?.appliedQuote = expected?.appliedQuote
            return current == expected
        }
        let quoted = Dictionary(uniqueKeysWithValues: p.positions.map { ($0.id, $0) })
        for index in next.positions.indices {
            next.positions[index].retainNewerQuote(from: quoted[next.positions[index].id])
        }
        next.movements=try revert(p.movements,before:change.before.movements,after:change.after.movements,retain:retained)
        // A row first created by an earlier batch can outlive that batch while another
        // active file observes it. Remove it when the final observing batch is undone.
        let created=Set(state.journal.flatMap { item in Set(item.after.movements.map(\.id)).subtracting(item.before.movements.map(\.id)) })
        let orphans=Set(change.observedMovements).intersection(created).subtracting(retained)
        for movementID in orphans {
            if let current=next.movements.first(where:{$0.id==movementID}),
               let expected=state.journal.reversed().compactMap({$0.after.movements.first(where:{$0.id==movementID})}).first {
                guard try same(current,expected) else {throw JournalError.conflict}
                next.movements.removeAll{$0.id==movementID}
            }
        }
        next.history=try revert(p.history,before:change.before.history,after:change.after.history)
        next.imports=try revert(p.imports,before:change.before.imports,after:change.after.imports)
        state.journal[i].undone=true; next.wealthState=state
        return next
    }
}
