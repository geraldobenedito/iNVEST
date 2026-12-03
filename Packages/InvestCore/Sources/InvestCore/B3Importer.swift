import Foundation
import CryptoKit
import CoreXLSX
import ZIPFoundation

public enum ImportFailure: LocalizedError {
    case unsupported, invalidFile, tooLarge, noRows, missingHeader, ambiguousPositions, ambiguousLoanOverlap, olderSnapshot
    public var errorDescription: String? {
        switch self {
        case .unsupported: "Escolha um extrato .xlsx ou .csv. Arquivos .xls e PDF precisam ser exportados novamente como Excel .xlsx."
        case .invalidFile: "Não foi possível ler este arquivo. Verifique se ele não está protegido por senha."
        case .tooLarge: "O arquivo excede o limite de importação. Exporte um período menor."
        case .noRows: "Nenhuma linha válida foi encontrada. Confira as pendências da importação."
        case .missingHeader: "O cabeçalho não corresponde a um extrato de posição, movimentação ou negociação da B3."
        case .ambiguousPositions: "Há linhas repetidas do mesmo título, conta e contrato. Revise a seleção antes de confirmar, para não contar o mesmo patrimônio duas vezes."
        case .ambiguousLoanOverlap: "As quantidades em empréstimo não correspondem às quantidades já incluídas na custódia. Confira as linhas do extrato antes de confirmar."
        case .olderSnapshot: "A data-base deste extrato é anterior à última posição importada. Use um extrato recente para não substituir a carteira por uma referência antiga."
        }
    }
}

public struct ImportPreview: Sendable {
    public var fingerprint: String
    public var filename: String
    public var positions: [Position]
    public var movements: [Movement]
    public var warnings: [String]
    public var sheets: [String]
    public var asOf: Date
    public var isPosition: Bool
    public var provider:ImportProvider = .b3
    public var parserVersion: Int { provider == .xp ? 4 : B3Importer.parserVersion }
    public var mergesPositions=false
    public var requiresReconciliation=false
    public var scopeOwnerID:String?
    public var removedPositionIDs:[String]=[]
    public var confirmedJointPositions:[String]=[]
    public init(fingerprint:String,filename:String,positions:[Position],movements:[Movement],warnings:[String],sheets:[String],asOf:Date,isPosition:Bool) {
        self.fingerprint=fingerprint;self.filename=filename;self.positions=positions;self.movements=movements
        self.warnings=warnings;self.sheets=sheets;self.asOf=asOf;self.isPosition=isPosition
    }
}

public struct TableSheet: Sendable {
    public var name: String
    public var rows: [[String]]
    public init(name: String, rows: [[String]]) { self.name = name; self.rows = rows }
}

public enum B3Importer {
    public static let parserVersion = 3
    public static func read(url:URL,asOf:Date) throws -> ImportPreview {
        let tables=try readTables(url:url)
        let hash=SHA256.hash(data:try Data(contentsOf:url)).map{String(format:"%02x",$0)}.joined()
        return try parse(sheets:tables,filename:url.lastPathComponent,fingerprint:hash,asOf:asOf)
    }
    public static func readTables(url:URL) throws -> [TableSheet] {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= 25_000_000 else { throw ImportFailure.tooLarge }
        let data = try Data(contentsOf: url)
        let sheets: [TableSheet]
        switch url.pathExtension.lowercased() {
        case "csv":
            guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) else { throw ImportFailure.invalidFile }
            sheets = [.init(name: url.deletingPathExtension().lastPathComponent, rows: parseCSV(text))]
        case "xlsx":
            let archive = try Archive(url: url, accessMode: .read)
            var expanded: UInt64 = 0
            for entry in archive {
                guard entry.uncompressedSize <= 30_000_000, expanded <= 60_000_000 - min(60_000_000, entry.uncompressedSize) else { throw ImportFailure.tooLarge }
                expanded += entry.uncompressedSize
            }
            guard let file = XLSXFile(filepath: url.path) else { throw ImportFailure.invalidFile }
            let shared = try file.parseSharedStrings()
            var tables: [TableSheet] = []
            var cellsRead = 0
            for workbook in try file.parseWorkbooks() {
                for (name, path) in try file.parseWorksheetPathsAndNames(workbook: workbook) {
                    let worksheet = try file.parseWorksheet(at: path)
                    var rows: [[String]] = []
                    for row in worksheet.data?.rows ?? [] {
                        cellsRead += row.cells.count
                        guard cellsRead < 500_000 else { throw ImportFailure.tooLarge }
                        var values: [String] = []
                        for cell in row.cells {
                            let column = columnIndex(cell.reference.column.value)
                            guard column < 256 else { throw ImportFailure.tooLarge }
                            if values.count <= column { values += Array(repeating: "", count: column - values.count + 1) }
                            if cell.type == .sharedString {
                                guard let shared, let index = cell.value.flatMap(Int.init), shared.items.indices.contains(index) else { throw ImportFailure.invalidFile }
                                let item = shared.items[index]
                                values[column] = item.text ?? item.richText.compactMap(\.text).joined()
                            } else { values[column] = cell.inlineString?.text ?? cell.value ?? "" }
                        }
                        rows.append(values)
                    }
                    tables.append(.init(name: name ?? path, rows: rows))
                }
            }
            sheets = tables
        default: throw ImportFailure.unsupported
        }
        return sheets
    }

    public static func parse(sheets: [TableSheet], filename: String, fingerprint: String, asOf: Date) throws -> ImportPreview {
        var positions: [Position] = [], movements: [Movement] = [], warnings: [String] = [], names: [String] = []
        var foundHeader = false, positionFile = false
        var occurrences: [String: Int] = [:]
        var legacyOccurrences: [String: Int] = [:]
        var loanRows: [Int: String] = [:]
        var includedLoans: [String: Decimal] = [:]
        for sheet in sheets {
            guard let headerIndex = sheet.rows.prefix(40).firstIndex(where: { row in
                let h = row.map(normalize)
                return index(h, ["produto", "ativo", "codigo de negociacao", "ticker", "codigo"]) != nil &&
                    (index(h, ["quantidade", "quantidade total", "quantidade disponivel"]) != nil || index(h, ["valor da operacao", "valor atualizado", "valor de mercado"]) != nil)
            }) else { warnings.append("\(sheet.name): aba sem cabeçalho reconhecido; não importada."); continue }
            foundHeader = true; names.append(sheet.name)
            let headers = sheet.rows[headerIndex].map(normalize)
            let isMovement = index(headers, ["movimentacao", "tipo de movimentacao", "tipo de operacao", "compra/venda"]) != nil ||
                (normalize(sheet.name).contains("negociac") && index(headers, ["data do negocio", "data"]) != nil)
            if !isMovement { positionFile = true }
            var inSummary = false
            for (offset, row) in sheet.rows.dropFirst(headerIndex + 1).enumerated() {
                if row.allSatisfy({ $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { continue }
                func field(_ aliases: [String]) -> String {
                    guard let i = index(headers, aliases), i < row.count else { return "" }
                    return row[i].trimmingCharacters(in: .whitespacesAndNewlines)
                }
                let product = field(["produto", "ativo", "codigo de negociacao", "ticker", "codigo"])
                if normalize(product).hasPrefix("total") { inSummary = true; continue }
                // B3 exports place a Total label and its numeric result on separate footer rows.
                if product.isEmpty && row.contains(where: { normalize($0) == "total" }) { inSummary = true; continue }
                if product.isEmpty && inSummary { continue }
                let location = "\(sheet.name), linha \(headerIndex + offset + 2)"
                guard !product.isEmpty else { warnings.append("\(location): produto vazio."); continue }
                inSummary = false
                let institution = field(["instituicao", "instituicao financeira", "corretora", "participante"])
                let tradingCode = field(["codigo de negociacao"])
                let symbol = !tradingCode.isEmpty && tradingCode != "-" ? tradingCode.uppercased() : extractSymbol(product)
                let quantityText = field(["quantidade", "quantidade total", "quantidade disponivel"])
                let quantity = FinancialFormat.parse(quantityText)
                if isMovement {
                    let description = field(["movimentacao", "tipo de movimentacao", "tipo de operacao", "compra/venda"])
                    let amountText = field(["valor da operacao", "valor total", "valor", "valor financeiro"])
                    let dateText = field(["data", "data do negocio", "data de liquidacao", "data da movimentacao"])
                    let amount = FinancialFormat.parse(amountText)
                    let withoutFinancialValue = amountText.isEmpty || amountText == "-"
                    guard let date = parseDate(dateText), date <= asOf.addingTimeInterval(86_399),
                          withoutFinancialValue || amount != nil else {
                        warnings.append("\(location): data ou valor da movimentação inválido."); continue
                    }
                    let kind = movementKind(description,direction:field(["entrada/saida","tipo"]))
                    // Keep a canonical row identity independent of formatting and file overlap.
                    let canonical = [symbol, normalize(institution), String(date.timeIntervalSince1970), normalize(description),
                                     NSDecimalNumber(decimal: quantity ?? 0).stringValue, amount.map { NSDecimalNumber(decimal: $0).stringValue } ?? "__sem_valor__",
                                     normalize(field(["entrada/saida", "entrada/saída", "tipo"]))].joined(separator: "|")
                    let occurrence = occurrences[canonical, default: 0]
                    occurrences[canonical] = occurrence + 1
                    let id = digest(canonical + "|\(occurrence)")
                    var legacyID: String?
                    if let amount {
                        let upper = product.uppercased()
                        let oldSymbol = upper.range(of: "\\b[A-Z]{4}[0-9]{1,2}\\b", options: .regularExpression).map { String(upper[$0]) } ?? product.trimmingCharacters(in: .whitespacesAndNewlines)
                        let oldCanonical = [oldSymbol, normalize(institution), String(date.timeIntervalSince1970), normalize(description),
                                            NSDecimalNumber(decimal: quantity ?? 0).stringValue, NSDecimalNumber(decimal: amount).stringValue,
                                            normalize(field(["entrada/saida", "entrada/saída", "tipo"]))].joined(separator: "|")
                        let oldOccurrence = legacyOccurrences[oldCanonical, default: 0]
                        legacyOccurrences[oldCanonical] = oldOccurrence + 1
                        let oldID = digest(oldCanonical + "|\(oldOccurrence)")
                        if oldID != id { legacyID = oldID }
                    }
                    movements.append(.init(id: id, date: date, symbol: symbol, institution: institution, kind: kind,
                                           description: description, quantity: quantity ?? 0, amount: amount, legacyImportID: legacyID))
                    if kind == .other { warnings.append("\(location): evento ‘\(description)’ mantido para revisão, sem alterar posição.") }
                } else {
                    guard let quantity, quantity >= 0 else { warnings.append("\(location): quantidade inválida."); continue }
                    if quantity == 0 { continue }
                    let valueText = field(["valor atualizado", "valor atualizado curva", "valor atualizado na curva", "valor de mercado", "valor total", "valor financeiro", "valor"])
                    var value = FinancialFormat.parse(valueText)
                    if value == nil, let price = FinancialFormat.parse(field(["preco de fechamento", "preco unitario", "preco", "cotacao"])) { value = price * quantity }
                    if let amount = value, amount < 0 { warnings.append("\(location): valor negativo exige revisão."); continue }
                    let issuer = field(["emissor", "instituicao emissora", "nome do emissor"])
                    let sheetName = normalize(sheet.name)
                    let isLoan = sheetName.contains("emprest")
                    if isLoan && normalize(field(["natureza"])) != "doador" {
                        warnings.append("\(location): empréstimo não incluído no patrimônio, pois a natureza não é Doador.")
                        continue
                    }
                    let assetClass = classify(product: product, sheet: sheet.name, type: field(["tipo"]))
                    let fixedCode = field(["codigo"])
                    let isBond = sheetName.contains("renda fixa")
                    let displaySymbol = isBond && !fixedCode.isEmpty && fixedCode != "-" ? fixedCode : symbol
                    let isin = field(["codigo isin", "codigo isin / distribuicao"])
                    let instrument = isBond ? displaySymbol : !isin.isEmpty && isin != "-" ? isin : symbol
                    let account = field(["conta"])
                    let contract = isLoan ? field(["numero de contrato", "contrato"]) : ""
                    let key = digest([isLoan ? "loan" : "position", normalize(instrument), normalize(institution), account, contract].joined(separator: "|"))
                    let assetKey = normalize(symbol + "|" + institution)
                    let reason = normalize(field(["motivo", "motivo indisponibilidade"]))
                    let lentInCustody = !isLoan && (reason.contains("emprest") || reason.contains("aluguel")) ? FinancialFormat.parse(field(["quantidade indisponivel"])) : nil
                    if let lentInCustody { includedLoans[assetKey, default: 0] += lentInCustody }
                    if isLoan { loanRows[positions.count] = assetKey }
                    var position = Position(id: key, symbol: displaySymbol, name: product, institution: institution.isEmpty ? "B3" : institution,
                                            issuer: issuer, assetClass: assetClass, quantity: quantity, marketValue: value,
                                            asOf: asOf, maturity: isLoan ? nil : parseDate(field(["vencimento", "data de vencimento"])),
                                            source: isLoan ? "Extrato B3 · empréstimo (doador)" : "Extrato B3", importIdentity: key,
                                            loanedQuantity: isLoan ? quantity : lentInCustody)
                    if !account.isEmpty {position.brokerage=BrokerHolding(provider:.b3,accountKey:digest(normalize(account)),securityKey:instrument,market:"B3")}
                    positions.append(position)
                    if value == nil { warnings.append("\(location): sem valor de avaliação; patrimônio ficará parcial.") }
                    if assetClass == .other { warnings.append("\(location): revise a classe do ativo \(symbol).") }
                }
            }
        }
        guard foundHeader else { throw ImportFailure.missingHeader }
        guard !positions.isEmpty || !movements.isEmpty else { throw ImportFailure.noRows }
        // A donor loan remains an owned asset unless custody explicitly includes it.
        // Matching unavailable quantities avoid adding the same economic holding twice.
        var coveredLoanRows: Set<Int> = []
        for key in Set(loanRows.values) {
            guard let covered = includedLoans[key], covered > 0 else { continue }
            let rows = loanRows.filter { $0.value == key }.map(\.key)
            let loanQuantity = rows.map { positions[$0].quantity }.reduce(0, +)
            guard covered == loanQuantity else { throw ImportFailure.ambiguousLoanOverlap }
            coveredLoanRows.formUnion(rows)
            warnings.append("Empréstimos já incluídos na custódia foram reconhecidos sem duplicar o patrimônio.")
        }
        positions = positions.enumerated().filter { !coveredLoanRows.contains($0.offset) }.map(\.element)
        let duplicateKeys = Dictionary(grouping: positions, by: \.id).filter { $0.value.count > 1 }.keys
        for _ in duplicateKeys { warnings.append("Há linhas repetidas do mesmo título, conta e contrato. Confira a seleção antes de confirmar.") }
        var seen: [String: Int] = [:]
        for i in positions.indices {
            let key = positions[i].id; let count = seen[key, default: 0]; seen[key] = count + 1
            if count > 0 { positions[i].id = key + "|parte-\(count + 1)" }
        }
        return .init(fingerprint: fingerprint, filename: filename, positions: positions, movements: movements,
                     warnings: warnings, sheets: names, asOf: asOf, isPosition: positionFile)
    }

    public static func applying(_ preview: ImportPreview, to portfolio: Portfolio) throws -> Portfolio {
        guard !preview.requiresReconciliation else{throw BrokerImportError.needsReconciliation}
        var copy = portfolio
        if copy.imports.contains(where: { $0.id == preview.fingerprint && ($0.parserVersion ?? 1) >= preview.parserVersion }) { return copy }
        if preview.isPosition {
            if !preview.mergesPositions, let last = copy.imports.filter({ $0.positions > 0 }).map(\.asOf).max(),
               Calendar.current.startOfDay(for: preview.asOf) < Calendar.current.startOfDay(for: last) {
                throw ImportFailure.olderSnapshot
            }
            let grouped = Dictionary(grouping: preview.positions) { $0.importIdentity ?? $0.id }
            guard grouped.values.allSatisfy({ $0.count == 1 }) else { throw ImportFailure.ambiguousPositions }
            if preview.mergesPositions {
                let removals=Set(preview.removedPositionIDs)
                guard copy.positions.filter({removals.contains($0.id)}).allSatisfy({MarketClient.brazilCalendar.startOfDay(for:$0.asOf)<=MarketClient.brazilCalendar.startOfDay(for:preview.asOf)}) else{throw ImportFailure.olderSnapshot}
                for incoming in preview.positions {
                    if let current=copy.positions.first(where:{$0.id==incoming.id}),MarketClient.brazilCalendar.startOfDay(for:incoming.asOf)<MarketClient.brazilCalendar.startOfDay(for:current.asOf) {throw ImportFailure.olderSnapshot}
                }
                let replaced=Set(preview.positions.map(\.id)).union(preview.removedPositionIDs)
                copy.positions.removeAll{replaced.contains($0.id)}
                copy.positions.append(contentsOf:preview.positions)
            } else {copy.positions = preview.positions}
            let canRecordHistory = !preview.mergesPositions || copy.positions.allSatisfy { MarketClient.brazilCalendar.startOfDay(for:$0.asOf)<=MarketClient.brazilCalendar.startOfDay(for:preview.asOf) }
            if canRecordHistory {copy.history.removeAll { Calendar.current.isDate($0.date, inSameDayAs: preview.asOf) }}
            if canRecordHistory && copy.unpricedCount == 0 {
                copy.history.append(.init(date: preview.asOf, total: copy.positions.compactMap(\.marketValue).reduce(0, +), source: "Extrato \(preview.provider.title)"))
                copy.history.sort { $0.date < $1.date }
            }
        }
        var byID: [String: Int] = [:]
        for i in copy.movements.indices { byID[copy.movements[i].id] = i }
        var inserted = 0
        for movement in preview.movements {
            if let index = byID[movement.id] ?? movement.legacyImportID.flatMap({ byID[$0] }) {
                byID.removeValue(forKey: copy.movements[index].id)
                copy.movements[index] = movement
                byID[movement.id] = index
            } else {
                byID[movement.id] = copy.movements.count
                copy.movements.append(movement); inserted += 1
            }
        }
        copy.movements.sort { $0.date > $1.date }
        copy.imports.removeAll { $0.id == preview.fingerprint }
        copy.imports.append(.init(id: preview.fingerprint, name: preview.filename, asOf: preview.asOf,
                                  positions: preview.positions.count, movements: inserted, parserVersion: preview.parserVersion))
        return copy
    }

    public static func normalize(_ value: String) -> String {
        value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
            .trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\u{feff}", with: "")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }
    private static func index(_ headers: [String], _ aliases: [String]) -> Int? {
        for alias in aliases { if let i = headers.firstIndex(of: normalize(alias)) { return i } }
        return nil
    }
    private static func columnIndex(_ letters: String) -> Int {
        letters.utf8.reduce(0) { $0 * 26 + Int($1) - 64 } - 1
    }
    private static func digest(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    public static func extractSymbol(_ product: String) -> String {
        let upper = product.uppercased()
        if let range = upper.range(of: "\\b[A-Z][A-Z0-9]{3}[0-9]{1,2}\\b", options: .regularExpression) { return String(upper[range]) }
        return product.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    public static func classify(product: String, sheet: String, type: String = "") -> AssetClass {
        let text = normalize(sheet + " " + product + " " + type)
        let source = normalize(sheet)
        let symbol = extractSymbol(product)
        if source.contains("renda fixa") || source.contains("tesouro") { return .fixedIncome }
        if ["IVVB11", "WRLD11", "GOLD11", "NASD11", "ACWI11", "EURP11", "SPXI11"].contains(symbol) { return .global }
        if symbol == "DIVO11" { return .brazilStocks }
        if source == "etf", normalize(type).contains("internacional") { return .global }
        if text.contains("imob") || text.contains("fii") || text.contains("fiagro") { return .realEstate }
        if text.range(of: "\\b(cdb|lci|lca|tesouro|debenture|cri|cra|lf|lft)\\b", options: .regularExpression) != nil { return .fixedIncome }
        if symbol.range(of: "^[A-Z][A-Z0-9]{3}[3-8]$", options: .regularExpression) != nil || text.contains("acoes") { return .brazilStocks }
        return .other
    }
    public static func parseDate(_ text: String) -> Date? {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "America/Sao_Paulo"); formatter.isLenient = false
        for format in ["dd/MM/yyyy", "yyyy-MM-dd", "dd/MM/yyyy HH:mm", "dd/MM/yyyy HH:mm:ss", "dd/MM/yyyyHH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        if let serial = Double(text), serial >= 20_000, serial <= 100_000 {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
            guard let base = calendar.date(from: DateComponents(year: 1899, month: 12, day: 30)),
                  let day = calendar.date(byAdding: .day, value: Int(serial), to: base) else { return nil }
            return day.addingTimeInterval(serial.truncatingRemainder(dividingBy: 1) * 86_400)
        }
        return nil
    }
    private static func movementKind(_ description:String,direction:String)->MovementKind {
        let text=normalize(description),flow=normalize(direction)
        if text=="compra" || text=="c" {return .buy}
        if text=="venda" || text=="v" {return .sell}
        if text.contains("transfer") {return .transfer}
        if ["provision","previst","amortiza","resgate","devolucao de capital"].contains(where:text.contains) {return .other}
        if ["taxa ","tarifa ","custo ","cobranca "].contains(where:text.hasPrefix) {return .other}
        let distribution=text=="juros" || ["dividendo","rendimento","juros sobre","juros pagos","pagamento de juros","juros semestrais","cupom","remuneracao de emprest"].contains(where:text.contains)
        if distribution,!flow.contains("saida"),!flow.contains("debito") {return .income}
        return .other
    }

    public static func parseCSV(_ input: String) -> [[String]] {
        let text = input.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let first = text.components(separatedBy: "\n").first ?? ""
        let separator: Character = first.filter { $0 == ";" }.count >= first.filter { $0 == "," }.count ? ";" : ","
        var result: [[String]] = [], row: [String] = [], cell = "", quoted = false
        var iterator = text.makeIterator(), pending: Character?
        while let character = pending ?? iterator.next() {
            pending = nil
            if character == "\"" {
                if quoted {
                    let next = iterator.next()
                    if next == "\"" { cell.append("\"") } else { quoted = false; pending = next }
                } else { quoted = true }
            } else if character == separator && !quoted { row.append(cell); cell = "" }
            else if character == "\n" && !quoted { row.append(cell); result.append(row); row = []; cell = "" }
            else { cell.append(character) }
        }
        if !cell.isEmpty || !row.isEmpty { row.append(cell); result.append(row) }
        return result
    }
}
