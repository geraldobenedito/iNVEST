import Foundation

/// Presentation classification, independent of whether the asset currently distributes income.
public enum IncomeAssetKind:String,CaseIterable,Identifiable,Sendable {
    case stocks,fiis,properties,fixedIncome,international,funds,pension,other
    public var id:String {rawValue}
    public var title:String {switch self {case .stocks:"Ações";case .fiis:"FIIs";case .properties:"Imóveis";case .fixedIncome:"Renda fixa";case .international:"Exterior e ETFs";case .funds:"Fundos";case .pension:"Previdência privada";case .other:"Outros"}}
    public var icon:String {switch self {case .stocks:"chart.line.uptrend.xyaxis";case .fiis:"building.2";case .properties:"house";case .fixedIncome:"building.columns";case .international:"globe.americas";case .funds:"square.stack.3d.up";case .pension:"clock.badge.checkmark";case .other:"square.grid.2x2"}}
    public static func classify(_ position:Position)->Self {
        if position.brokerage?.isPrivatePension == true {return .pension}
        switch position.assetClass {
        case .brazilStocks:return .stocks
        case .realEstate:return .fiis
        case .fixedIncome:return .fixedIncome
        case .global:return .international
        case .other:
            let name=B3Importer.normalize(position.name+" "+position.symbol)
            return position.brokerage?.quantityIsReported == false || name.contains("fundo") || name.range(of:#"\b(fim|fic|fia|fif)\b"#,options:.regularExpression) != nil ? .funds:.other
        }
    }
}
public struct IncomeAssetGroup:Identifiable,Sendable {
    public var kind:IncomeAssetKind
    public var id:IncomeAssetKind {kind}
    public var rows:[PassiveAsset]
    public var knownValue:Decimal
    public var unvaluedCount:Int
    public var monthlyIncome:Decimal?
    public var missingIncomeCount:Int
    public var incomeIsPartial:Bool
    public var hasKnownValue:Bool {rows.count>unvaluedCount}
}
public struct IncomeAssetBreakdown:Sendable {
    public var groups:[IncomeAssetGroup]
    public var count:Int {groups.reduce(0){$0+$1.rows.count}}
    public var knownValue:Decimal {groups.reduce(0){$0+$1.knownValue}}
    public var unvaluedCount:Int {groups.reduce(0){$0+$1.unvaluedCount}}
    public var monthlyIncome:Decimal? {let known=groups.compactMap(\.monthlyIncome);return known.isEmpty ? nil:known.reduce(0,+)}
    public var incomeIsPartial:Bool {groups.contains(where:\.incomeIsPartial)}
    public func valueShare(_ group:IncomeAssetGroup)->Decimal? {knownValue>0 && group.hasKnownValue ? group.knownValue/knownValue*100:nil}
    public func incomeShare(_ group:IncomeAssetGroup)->Decimal? {guard let total=monthlyIncome,total>0,let income=group.monthlyIncome else{return nil};return income/total*100}
}
public enum IncomeAssetBreakdownEngine {
    /// Inputs are already scoped and economically weighted. Never apply family percentages again.
    public static func build(_ rows:[PassiveAsset])->IncomeAssetBreakdown {
        let grouped=Dictionary(grouping:rows,by:\.kind)
        return .init(groups:IncomeAssetKind.allCases.compactMap {kind in
            guard let items=grouped[kind],!items.isEmpty else{return nil}
            let producers=items.filter{$0.asset.purpose == .distributes},known=producers.compactMap(\.monthlyIncome)
            return .init(kind:kind,rows:items.sorted {a,b in
                if a.asset.value != b.asset.value {return (a.asset.value ?? -1)>(b.asset.value ?? -1)}
                return a.asset.name==b.asset.name ? a.id<b.id:a.asset.name<b.asset.name
            },knownValue:items.compactMap(\.asset.value).reduce(0,+),unvaluedCount:items.filter{$0.asset.value==nil}.count,monthlyIncome:known.isEmpty ? nil:known.reduce(0,+),missingIncomeCount:producers.filter{$0.monthlyIncome==nil}.count,incomeIsPartial:producers.contains{$0.incomeIsPartial || $0.monthlyIncome==nil})
        })
    }
}
