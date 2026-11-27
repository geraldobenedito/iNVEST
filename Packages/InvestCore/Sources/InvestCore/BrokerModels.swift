import Foundation

public enum ImportProvider:String,Codable,CaseIterable,Sendable {case b3,xp,ubs
    public var title:String {switch self {case .b3:"B3";case .xp:"XP Investimentos";case .ubs:"UBS"}}
}
public struct BrokerLot:Codable,Sendable,Equatable {
    public var date:Date
    public var origin:String
    public var quantity:Decimal
    public var reportedCost:Decimal?
    public var costCurrency:String?
}
public struct BrokerHolding:Codable,Sendable,Equatable {
    public var provider:ImportProvider
    public var accountKey:String?
    public var securityKey:String
    public var market:String
    public var valueCurrency:String
    public var quantityIsReported:Bool
    public var lots:[BrokerLot]
    public var isPrivatePension: Bool?
    public init(provider:ImportProvider,accountKey:String?=nil,securityKey:String,market:String="B3",valueCurrency:String="BRL",quantityIsReported:Bool=true,lots:[BrokerLot]=[]) {self.provider=provider;self.accountKey=accountKey;self.securityKey=securityKey;self.market=market;self.valueCurrency=valueCurrency;self.quantityIsReported=quantityIsReported;self.lots=lots}
}
public enum BrokerImportError:LocalizedError {
    case unrecognized,unsupportedXLS,identityRequired,currency,needsReconciliation,duplicateTarget,jointHolding
    public var errorDescription:String? {switch self {
    case .unrecognized:"Este arquivo não corresponde ao layout selecionado. Confira a instituição e o relatório exportado."
    case .unsupportedXLS:"Este XLS é binário. Exporte como XLSX. O XLS em formato de tabela HTML exportado pela UBS é aceito diretamente."
    case .identityRequired:"Informe o código e o mercado das ações UBS. Este relatório não identifica a empresa."
    case .currency:"A moeda de avaliação deste relatório não é BRL. O valor não será somado em reais sem uma conversão identificada."
    case .needsReconciliation:"Confira as correspondências com posições já existentes antes de confirmar."
    case .jointHolding:"Confirme que este extrato informa a posição integral do bem conjunto. As participações serão preservadas; o valor não será multiplicado pela divisão entre os titulares."
    case .duplicateTarget:"Duas linhas foram associadas à mesma posição existente. Revise a conciliação para não duplicar ou descartar lotes."
    }}
}
