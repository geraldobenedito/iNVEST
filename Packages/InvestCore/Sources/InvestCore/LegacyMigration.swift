import Foundation
import CSQLite

public enum LegacyMigration {
    public static func read(databaseURL: URL) throws -> [Position] {
        var db: OpaquePointer?
        guard sqlite3_open_v2(databaseURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            if let db { sqlite3_close(db) }
            throw ImportFailure.invalidFile
        }
        defer { sqlite3_close(db) }
        let sql = """
        with latest as (select codigo, max(id) as id from cotacoes group by codigo)
        select compras.id, compras.papel, compras.valor, compras.quantidade, compras.taxas,
               cotacoes.nome, cotacoes.ultimo, cotacoes.data
        from compras left join latest on compras.papel = latest.codigo
        left join cotacoes on cotacoes.id = latest.id
        order by compras.id
        """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw ImportFailure.invalidFile }
        defer { sqlite3_finalize(statement) }
        func text(_ i: Int32) -> String {
            guard let value = sqlite3_column_text(statement, i) else { return "" }
            return String(cString: value)
        }
        func decimal(_ i: Int32) -> Decimal? { FinancialFormat.parse(text(i)) }
        var result: [Position] = []
        var status = sqlite3_step(statement)
        while status == SQLITE_ROW {
            let symbol = text(1), price = decimal(6), quantity = decimal(3) ?? 0
            let value = price.flatMap { $0 > 0 ? $0 * quantity : nil }
            let original = decimal(2)
            let cost = original.map { $0 * quantity + (decimal(4) ?? 0) }
            let date = B3Importer.parseDate(text(7)) ?? .distantPast
            result.append(.init(id: "legacy-" + text(0), symbol: symbol, name: text(5).isEmpty ? symbol : text(5),
                                institution: "Carteira anterior", assetClass: B3Importer.classify(product: symbol, sheet: ""),
                                quantity: quantity, marketValue: value, costBasis: cost, asOf: date,
                                source: "iNVEST 1.0 · cache histórico"))
            status = sqlite3_step(statement)
        }
        guard status == SQLITE_DONE else { throw ImportFailure.invalidFile }
        return result
    }
}
