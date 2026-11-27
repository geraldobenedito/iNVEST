import Foundation
import CryptoKit

/// Position statements only: forecasts, cash and unvested awards never become received income.
public enum BrokerImporter {
    static func hash(_ value:String)->String {SHA256.hash(data:Data(value.utf8)).map{String(format:"%02x",$0)}.joined()}
    public static func read(url:URL,provider:ImportProvider,asOf:Date,symbol:String="",market:String="",account:String="") throws -> ImportPreview {
        if provider == .b3 {return try B3Importer.read(url:url,asOf:asOf)}
        guard (try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0)<=25_000_000 else{throw ImportFailure.tooLarge}
        let data=try Data(contentsOf:url)
        let identity = provider == .ubs ? [symbol.uppercased(),market.uppercased(),B3Importer.normalize(account),String(MarketClient.brazilCalendar.startOfDay(for:asOf).timeIntervalSince1970)].joined(separator:"|"):""
        let fingerprint=provider.rawValue+"-"+hash(data.base64EncodedString()+"|"+identity)
        switch provider {
        case .xp:return try parseXP(sheets:B3Importer.readTables(url:url),filename:url.lastPathComponent,fingerprint:fingerprint,asOf:asOf)
        case .ubs:
            let sheets:[TableSheet]
            if url.pathExtension.lowercased()=="xls" {
                guard let html=String(data:data,encoding:.utf8) ?? String(data:data,encoding:.windowsCP1252),html.lowercased().contains("<table") else{throw BrokerImportError.unsupportedXLS}
                sheets=[TableSheet(name:"UBS Holdings",rows:try htmlRows(html))]
            } else {sheets=try B3Importer.readTables(url:url)}
            return try parseUBS(sheets:sheets,filename:url.lastPathComponent,fingerprint:fingerprint,asOf:MarketClient.brazilCalendar.startOfDay(for:asOf),symbol:symbol,market:market,account:account)
        case .b3:throw BrokerImportError.unrecognized
        }
    }
    static func result(_ positions:[Position],_ warnings:[String],_ names:[String],_ filename:String,_ fingerprint:String,_ asOf:Date,_ provider:ImportProvider)throws->ImportPreview {
        guard !positions.isEmpty else{throw ImportFailure.noRows}
        guard Set(positions.map(\.id)).count==positions.count else{throw ImportFailure.ambiguousPositions}
        var p=ImportPreview(fingerprint:fingerprint,filename:filename,positions:positions,movements:[],warnings:warnings,sheets:names,asOf:asOf,isPosition:true)
        p.provider=provider;p.mergesPositions=true;p.requiresReconciliation=true;return p
    }
    public static func parseXP(sheets:[TableSheet],filename:String,fingerprint:String,asOf:Date)throws->ImportPreview {
        var positions:[Position]=[],warnings:[String]=[],reportDate=asOf
        var recognized=false,account:String?
        var pensionIndices: [String: Int] = [:]
        for sheet in sheets {
            for row in sheet.rows.prefix(10) {for cell in row where B3Importer.normalize(cell).contains("conta:") {
                if let r=cell.range(of:#"Conta:\s*([^|]+)"#,options:[.regularExpression,.caseInsensitive]) {account=hash(B3Importer.normalize(String(cell[r]).replacingOccurrences(of:"conta:",with:"",options:.caseInsensitive).trimmingCharacters(in:.whitespaces)))}
                if let r=cell.range(of:#"\d{2}/\d{2}/\d{4}"#,options:.regularExpression),let date=B3Importer.parseDate(String(cell[r])) {reportDate=date}
            }}
            var section="",headers:[String]=[],category="",forecasts=false,loans=false
            var loanQuantities:[String:Decimal]=[:]
            var pensionSubtotal: Decimal?
            var parsedPensionTotal: Decimal = 0
            for row in sheet.rows {
                func cell(_ i:Int)->String {i<row.count ? row[i].trimmingCharacters(in:.whitespacesAndNewlines):""}
                let label=cell(0),key=B3Importer.normalize(label),normalized=row.map(B3Importer.normalize)
                if key=="dividendos, proventos e outras distribuicoes" || key=="proventos" {forecasts=true;headers=[];warnings.append("Proventos provisionados da XP são previsões: não entram no patrimônio nem no extrato de recebidos.");continue}
                if key=="custodia remunerada" {loans=true;forecasts=false;headers=[];continue}
                if normalized.contains("% alocacao") {
                    headers=normalized;category=key;recognized=true;continue
                }
                let sections=["acoes","fundos de investimentos","tesouro direto","fundos imobiliarios","renda fixa","acoes e fundos imobiliarios","previdencia privada"]
                if sections.contains(key) {
                    section=key;headers=[]
                    if key == "previdencia privada", !forecasts, !loans {
                        pensionSubtotal = row.dropFirst().compactMap(FinancialFormat.parse).last
                    }
                    continue
                }
                guard !label.isEmpty,!headers.isEmpty,!forecasts else{continue}
                func value(_ aliases:[String])->String {guard let i=headers.firstIndex(where:aliases.contains) else{return ""};return cell(i)}
                if loans {
                    if let qty=FinancialFormat.parse(value(["quantidade"])),qty>0 {loanQuantities[label,default:0]+=qty};continue
                }
                guard let amount=FinancialFormat.parse(value(["saldo","saldo a mercado"])),amount>=0 else{warnings.append("\(label): saldo não reconhecido; linha não importada.");continue}
                if section == "previdencia privada" {
                    parsedPensionTotal += amount
                    let securityKey = "previdencia|" + key
                    let id = "xp-" + hash((account ?? "unknown") + "|" + securityKey)
                    let cost = FinancialFormat.parse(value(["valor aplicado"]))
                    if let index = pensionIndices[id] {
                        positions[index].marketValue = (positions[index].marketValue ?? 0) + amount
                        if let old = positions[index].costBasis, let cost {
                            positions[index].costBasis = old + cost
                        } else {
                            positions[index].costBasis = nil
                        }
                    } else {
                        var position = Position(id: id, symbol: label, name: label, institution: "XP Investimentos",
                                                assetClass: .other, quantity: 1, marketValue: amount, costBasis: cost,
                                                asOf: reportDate, source: "Extrato XP · previdência privada", importIdentity: id)
                        var brokerage = BrokerHolding(provider: .xp, accountKey: account, securityKey: securityKey,
                                                      quantityIsReported: false)
                        brokerage.isPrivatePension = true
                        position.brokerage = brokerage
                        pensionIndices[id] = positions.count
                        positions.append(position)
                    }
                    continue
                }
                let qty=FinancialFormat.parse(value(["qtd. total","quantidade de cotas","quantidade"]))
                let missingQuantity=qty==nil && section=="fundos de investimentos"
                guard missingQuantity || (qty ?? 0)>0 else{warnings.append("\(label): quantidade inválida; linha não importada.");continue}
                let quantity=qty ?? 1
                let maturity=B3Importer.parseDate(value(["vencimento","data vencimento"]))
                let acquired=B3Importer.parseDate(value(["data aplicacao"]))
                let assetClass:AssetClass = section=="fundos imobiliarios" ? .realEstate : section=="tesouro direto" || section=="renda fixa" ? .fixedIncome : section=="fundos de investimentos" ? .other : category.contains("global") || category.contains("alternativos") ? .global:.brazilStocks
                let listed=section=="acoes" || section=="fundos imobiliarios"
                let securityKey=listed ? label.uppercased():[key,maturity.map{String($0.timeIntervalSince1970)} ?? "",acquired.map{String($0.timeIntervalSince1970)} ?? ""].joined(separator:"|")
                let id="xp-"+hash((account ?? "unknown")+"|"+securityKey)
                let cost=FinancialFormat.parse(value(["valor aplicado"])) ?? FinancialFormat.parse(value(["preco medio","preco medio (abertura)"])).map{$0*quantity}
                var position=Position(id:id,symbol:label,name:label,institution:"XP Investimentos",assetClass:assetClass,quantity:quantity,marketValue:amount,costBasis:cost,asOf:reportDate,maturity:maturity,source:"Extrato XP · posição detalhada",importIdentity:id)
                position.brokerage=BrokerHolding(provider:.xp,accountKey:account,securityKey:securityKey,quantityIsReported:!missingQuantity)
                positions.append(position)
                if missingQuantity {warnings.append("\(label): o relatório não informa cotas. Apenas saldo e custo total foram importados; quantidade e preço por cota ficam indisponíveis.")}
            }
            if let pensionSubtotal, abs(pensionSubtotal - parsedPensionTotal) > Decimal(1) / 100 {
                warnings.append("Previdência XP: o saldo das linhas difere do subtotal da seção. Pode haver saldo não reconhecido; confira o extrato.")
            }
            for (symbol,qty) in loanQuantities {
                if let i=positions.firstIndex(where:{$0.symbol==symbol}),qty<=positions[i].quantity {
                    positions[i].loanedQuantity=qty
                } else {throw ImportFailure.ambiguousLoanOverlap}
            }
            if !loanQuantities.isEmpty {warnings.append("Custódia remunerada já incluída na posição: não foi somada novamente. A quantidade é a informada no relatório, sem inferir vigência do contrato.")}
            if let cashRow=sheet.rows.firstIndex(where:{$0.map(B3Importer.normalize).contains("saldo disponivel")}),sheet.rows.indices.contains(cashRow+1),let col=sheet.rows[cashRow].map(B3Importer.normalize).firstIndex(of:"saldo disponivel"),col<sheet.rows[cashRow+1].count,let cash=FinancialFormat.parse(sheet.rows[cashRow+1][col]) {
                warnings.append("Saldo disponível XP: \(FinancialFormat.money(cash)). Não adicionado ao caixa; confira seu saldo consolidado em separado para evitar duplicidade.")
            }
        }
        guard recognized else{throw BrokerImportError.unrecognized}
        if !pensionIndices.isEmpty {
            warnings.append("Previdência XP: saldos de linhas do mesmo fundo foram consolidados. O relatório não informa cotas.")
        }
        return try result(positions,Array(Set(warnings)).sorted(),sheets.map(\.name),filename,fingerprint,reportDate,.xp)
    }
    public static func parseUBS(sheets:[TableSheet],filename:String,fingerprint:String,asOf:Date,symbol:String,market:String,account:String="")throws->ImportPreview {
        let ticker=symbol.trimmingCharacters(in:.whitespacesAndNewlines).uppercased(),exchange=market.trimmingCharacters(in:.whitespacesAndNewlines).uppercased()
        guard ticker.range(of:#"^[A-Z][A-Z0-9.\-]{0,14}$"#,options:.regularExpression) != nil,["NYSE","NASDAQ"].contains(exchange) else{throw BrokerImportError.identityRequired}
        var lots:[BrokerLot]=[],value:Decimal=0,unavailable:Decimal=0,warnings:[String]=[],recognized=false,reportedTotal:Decimal?
        for sheet in sheets {
            var headers:[String]=[],source=""
            for row in sheet.rows {
                let normalized=row.map(B3Importer.normalize)
                if normalized.contains("shares available") && normalized.contains("acquisition date (m/d/yyyy)") {
                    headers=normalized;recognized=true
                    guard headers.contains(where:{$0.contains("available value") && $0.contains("(brl)")}) else{throw BrokerImportError.currency}
                    continue
                }
                if normalized.contains("amount (brl)") {headers=[];continue}
                guard !headers.isEmpty else{continue}
                func field(_ match:(String)->Bool)->String {guard let i=headers.firstIndex(where:match),i<row.count else{return ""};return row[i].trimmingCharacters(in:.whitespacesAndNewlines)}
                let label=field{$0=="source"}
                if ["total","total available shares value"].contains(B3Importer.normalize(label)) {reportedTotal=FinancialFormat.parse(field{$0.contains("available value")});continue}
                guard let date=usDate(field{$0=="acquisition date (m/d/yyyy)"}) else {
                    if !label.isEmpty,!B3Importer.normalize(label).contains("total"),!B3Importer.normalize(label).contains("value"),B3Importer.normalize(label) != "shares" {source=label};continue
                }
                guard let qty=FinancialFormat.parse(field{$0=="shares available"}),qty>=0,let blocked=FinancialFormat.parse(field{$0=="shares unavailable"}),blocked>=0,let amount=FinancialFormat.parse(field{$0.contains("available value")}),amount>=0 else{throw ImportFailure.invalidFile}
                if qty+blocked==0 {continue}
                guard date<=asOf.addingTimeInterval(86_399) else{throw ImportFailure.olderSnapshot}
                value+=amount;unavailable+=blocked
                let cost=FinancialFormat.parse(field{$0.contains("cost / other basis")})
                let currency=headers.contains(where:{$0.contains("cost / other basis") && $0.contains("(usd)")}) ? "USD":nil
                lots.append(BrokerLot(date:date,origin:label.isEmpty ? source:label,quantity:qty+blocked,reportedCost:cost,costCurrency:currency))
            }
        }
        guard recognized else{throw BrokerImportError.unrecognized}
        guard !lots.isEmpty else{throw ImportFailure.noRows}
        if let reportedTotal,unavailable==0 {
            let difference=abs(reportedTotal-value)
            guard difference<=Decimal(lots.count)/100 else{throw ImportFailure.invalidFile}
            if difference>0 {warnings.append("A soma dos lotes difere do total por arredondamento. A avaliação usa o total disponível informado pela UBS.")}
            value=reportedTotal
        }
        let securityKey=exchange+":"+ticker
        let accountKey=account.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? nil:hash(B3Importer.normalize(account))
        let id="ubs-"+hash((accountKey ?? "unknown")+"|"+securityKey)
        var p=Position(id:id,symbol:ticker,name:securityKey,institution:"UBS",assetClass:.global,quantity:lots.map(\.quantity).reduce(0,+),marketValue:unavailable>0 ? nil:value,asOf:asOf,source:"UBS Holdings · avaliação BRL",importIdentity:id)
        p.brokerage=BrokerHolding(provider:.ubs,accountKey:accountKey,securityKey:securityKey,market:exchange,lots:lots)
        warnings.append("Somente ações adquiridas entram no patrimônio. Concessões RSU ainda não adquiridas (Outstanding Awards) e totais do relatório foram excluídos.")
        warnings.append("Avaliação em BRL conforme o relatório. Cost / Other Basis em USD foi preservado por lote, sem conversão ou atribuição de custo médio em reais.")
        warnings.append("Caixa UBS não é adicionado ao caixa consolidado. Confira esse saldo em separado para evitar duplicidade. Confirme a data-base e a identificação da empresa: não constam nas linhas das ações.")
        if unavailable>0 {warnings.append("Há ações indisponíveis sem avaliação completa. O valor da posição fica pendente, preservando a quantidade total.")}
        return try result([p],warnings,sheets.map(\.name),filename,fingerprint,asOf,.ubs)
    }
    static func usDate(_ value:String)->Date? {let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX");f.calendar=MarketClient.brazilCalendar;f.timeZone=MarketClient.brazilCalendar.timeZone;f.dateFormat="M/d/yyyy";f.isLenient=false;return f.date(from:value)}
    /// Treat HTML as inert text. Never render, execute scripts, follow links or load remote resources.
    public static func htmlRows(_ html:String)throws->[[String]] {
        guard html.utf8.count<=25_000_000 else{throw ImportFailure.tooLarge}
        let rows=try NSRegularExpression(pattern:"<tr\\b[^>]*>([\\s\\S]*?)</tr>",options:.caseInsensitive)
        let cells=try NSRegularExpression(pattern:"<t[dh]\\b[^>]*>([\\s\\S]*?)</t[dh]>",options:.caseInsensitive)
        let text=html as NSString;var output:[[String]]=[];var count=0
        for match in rows.matches(in:html,range:NSRange(location:0,length:text.length)) {
            let line=text.substring(with:match.range(at:1)),ns=line as NSString
            let values=cells.matches(in:line,range:NSRange(location:0,length:ns.length)).map {m in decodeHTML(ns.substring(with:m.range(at:1)))}
            count+=values.count;guard count<500_000,values.count<256 else{throw ImportFailure.tooLarge}
            output.append(values)
        }
        guard !output.isEmpty else{throw BrokerImportError.unrecognized};return output
    }
    static func decodeHTML(_ text:String)->String {
        var s=text.replacingOccurrences(of:"<(script|style)\\b[^>]*>[\\s\\S]*?</\\1>",with:"",options:[.regularExpression,.caseInsensitive]).replacingOccurrences(of:"<[^>]+>",with:" ",options:.regularExpression)
        let regex=try! NSRegularExpression(pattern:"&#(x[0-9a-fA-F]+|[0-9]+);")
        for m in regex.matches(in:s,range:NSRange(s.startIndex...,in:s)).reversed() {
            let code=(s as NSString).substring(with:m.range(at:1));let number=code.hasPrefix("x") ? UInt32(code.dropFirst(),radix:16):UInt32(code)
            if let number,let scalar=UnicodeScalar(number),let range=Range(m.range,in:s) {s.replaceSubrange(range,with:String(scalar))}
        }
        for (entity,value) in [("&nbsp;"," "),("&lt;","<"),("&gt;",">"),("&quot;","\""),("&apos;","'"),("&amp;","&")] {s=s.replacingOccurrences(of:entity,with:value)}
        return s.replacingOccurrences(of:"\\s+",with:" ",options:.regularExpression).trimmingCharacters(in:.whitespacesAndNewlines)
    }
}
