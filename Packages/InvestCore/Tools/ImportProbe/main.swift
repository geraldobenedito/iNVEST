import Foundation
import InvestCore

@main struct ImportProbe {
    static func main() throws {
        let args = Array(CommandLine.arguments.dropFirst())
        if args.first=="--review" {
            guard args.count>=4,let provider=ImportProvider(rawValue:args[1]),let date=B3Importer.parseDate(args[3]) else{print("Usage: ImportProbe --review b3|xp|ubs report.xls[x] dd/MM/yyyy [baseline-b3.xlsx]");return}
            let url=URL(fileURLWithPath:args[2]),original=try Data(contentsOf:url)
            let incoming=try BrokerImporter.read(url:url,provider:provider,asOf:date,symbol:"ACN",market:"NYSE",account:"validation-account")
            var base=Portfolio()
            if args.count>4 {base=try B3Importer.applying(B3Importer.read(url:URL(fileURLWithPath:args[4]),asOf:date),to:base)}
            let start=Date();let plan=ImportReviewEngine.prepare(incoming,canonical:base);let elapsed=Date().timeIntervalSince(start)*1000
            let next=try ImportJournal.apply(plan.selection(),to:base)
            let repeated=try ImportJournal.apply(plan.selection(),to:next)
            precondition(next.positions==repeated.positions)
            if let batch=next.wealthState.journal.last {let undone=try ImportJournal.undo(batch.id,in:next);precondition(undone.positions.sorted{$0.id<$1.id}==base.positions.sorted{$0.id<$1.id})}
            let after=try Data(contentsOf:url);precondition(after==original)
            print("Review groups:",Dictionary(uniqueKeysWithValues:ImportReviewGroup.allCases.map{($0.rawValue,plan.groups[$0]?.count ?? 0)}))
            print(String(format:"Review preparation: %.2f ms",elapsed))
            print("Safe selection, repeat, undo, source integrity: passed. No financial values printed or user portfolio modified.");return
        }
        if args.first=="--broker" {
            guard args.count>=4,let provider=ImportProvider(rawValue:args[1]),let date=B3Importer.parseDate(args[3]) else {
                print("Usage: ImportProbe --broker xp|ubs report.xls[x] dd/MM/yyyy [symbol market]");return
            }
            let url=URL(fileURLWithPath:args[2]),original=try Data(contentsOf:url)
            let preview=try BrokerImporter.read(url:url,provider:provider,asOf:date,symbol:args.count>4 ? args[4]:"",market:args.count>5 ? args[5]:"",account:"validation-account")
            let resolved=try ImportReconciliation.resolve(preview,in:Portfolio())
            let imported=try ImportJournal.apply(resolved,to:Portfolio())
            let repeated=try ImportJournal.apply(ImportReconciliation.resolve(preview,in:imported),to:imported)
            precondition(imported.positions==repeated.positions)
            precondition(imported.wealthState.journal.count==repeated.wealthState.journal.count)
            let decoded=try JSONDecoder().decode(Portfolio.self,from:JSONEncoder().encode(imported))
            precondition(decoded.positions==imported.positions)
            let undone=try ImportJournal.undo(imported.wealthState.journal.last!.id,in:imported)
            precondition(undone.positions.isEmpty && undone.imports.isEmpty)
            let after=try Data(contentsOf:url);precondition(original==after)
            print("Provider:",provider.title,"Positions:",imported.positions.count,"Total BRL:",NSDecimalNumber(decimal:imported.total).stringValue)
            print("Quantities:",imported.positions.map{NSDecimalNumber(decimal:$0.quantity).stringValue}.joined(separator:","))
            print("Source lots:",imported.positions.compactMap(\.brokerage).flatMap(\.lots).count,"Warnings:",preview.warnings.count)
            print("Reimport, persistence, undo and source integrity: passed. No user portfolio modified.");return
        }
        guard args.count >= 3, let date = B3Importer.parseDate(args[2]) else {
            print("Usage: ImportProbe position.xlsx movement.xlsx dd/MM/yyyy [independent-controls.json]"); return
        }
        let positionURL = URL(fileURLWithPath: args[0]), movementURL = URL(fileURLWithPath: args[1])
        let before = [try Data(contentsOf: positionURL), try Data(contentsOf: movementURL)]
        let position = try B3Importer.read(url: positionURL, asOf: date)
        let movement = try B3Importer.read(url: movementURL, asOf: date)
        let first = try B3Importer.applying(position, to: Portfolio())
        let combined = try B3Importer.applying(movement, to: first)
        let repeatPosition = try B3Importer.applying(position, to: combined)
        let repeated = try B3Importer.applying(movement, to: repeatPosition)
        let reverse = try B3Importer.applying(position, to: B3Importer.applying(movement, to: Portfolio()))
        precondition(combined.positions == repeated.positions && combined.positions == reverse.positions)
        let events = Dictionary(uniqueKeysWithValues: combined.movements.map { ($0.id, $0) })
        precondition(events == Dictionary(uniqueKeysWithValues: repeated.movements.map { ($0.id, $0) }))
        precondition(events == Dictionary(uniqueKeysWithValues: reverse.movements.map { ($0.id, $0) }))
        let restored = try JSONDecoder().decode(Portfolio.self, from: JSONEncoder().encode(combined))
        precondition(restored.positions == combined.positions && restored.movements == combined.movements)
        var legacy = Portfolio()
        legacy.movements = movement.movements.filter { $0.amount != nil }.map {
            var row = $0; row.id = row.legacyImportID ?? row.id; return row
        }
        legacy.imports = [.init(id: movement.fingerprint, name: movement.filename, asOf: date,
                                positions: 0, movements: legacy.movements.count)]
        let repaired = try B3Importer.applying(movement, to: legacy)
        precondition(events == Dictionary(uniqueKeysWithValues: repaired.movements.map { ($0.id, $0) }))
        let after = [try Data(contentsOf: positionURL), try Data(contentsOf: movementURL)]
        precondition(before == after)
        if args.count > 3 {
            struct Controls: Decodable { var positions: Int; var movements: Int; var total: String; var movementsWithoutAmount: Int }
            let controls = try JSONDecoder().decode(Controls.self, from: Data(contentsOf: URL(fileURLWithPath: args[3])))
            precondition(controls.positions == combined.positions.count)
            precondition(controls.movements == combined.movements.count)
            precondition(FinancialFormat.parse(controls.total) == combined.total)
            precondition(controls.movementsWithoutAmount == combined.movements.filter { $0.amount == nil }.count)
            print("Independent XLSX controls: matched")
        }
        print("Positions:", combined.positions.count, "Movements:", combined.movements.count)
        print("Unpriced positions:", combined.unpricedCount, "Nonfinancial movements:", combined.movements.filter { $0.amount == nil }.count)
        print("Total:", FinancialFormat.money(combined.total))
        print("Classes:", Dictionary(grouping: combined.positions, by: \.assetClass).mapValues(\.count))
        print("Position warnings:", position.warnings.count, "Movement warnings:", movement.warnings.count)
        print("Reimport, reverse order, persistence and legacy repair: matched. Original files: unchanged.")
    }
}
