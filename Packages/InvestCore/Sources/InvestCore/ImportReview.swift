import Foundation

public enum ImportReviewGroup:String,CaseIterable,Identifiable,Sendable {
    case updated,new,absent,attention
    public var id:String {rawValue}
    public var title:String {switch self {case .updated:"Atualizações";case .new:"Novos investimentos";case .absent:"Ausentes no extrato";case .attention:"Casos a conferir"}}
    public var icon:String {switch self {case .updated:"arrow.triangle.2.circlepath";case .new:"plus.circle";case .absent:"minus.circle";case .attention:"exclamationmark.triangle"}}
}
public struct ImportReviewItem:Identifiable,Sendable {
    public var id:String
    public var position:Position
    public var group:ImportReviewGroup
    public var targetID:String?
    public var valueText:String
    public var quantityText:String
    public var detail:String
    public var joint:Bool
}
/// An immutable, owner-scoped analysis. Build off the main actor and reuse for every interaction.
public struct ImportReviewPlan:Sendable {
    public var preview:ImportPreview
    public var portfolio:Portfolio
    public var matches:[PositionMatch]
    public var groups:[ImportReviewGroup:[ImportReviewItem]]
    public var alreadyImported:Bool
    public var hasPreviousParser:Bool
    public var removalExplanation:String
    public func selection(excluded:Set<String>=[],choices:[String:String]=[:],removeAbsent:Bool=false,confirmJoint:Bool=false)throws->ImportPreview {
        var p=preview
        let attention=Set(matches.filter{$0.needsChoice && choices[$0.id]==nil}.map(\.id))
        p.positions.removeAll{excluded.contains($0.id) || attention.contains($0.id)}
        if confirmJoint {p.confirmedJointPositions=matches.compactMap{match in
            guard !excluded.contains(match.id),let target=choices[match.id] ?? match.automaticID,(portfolio.family?.assignments["position:"+target]?.count ?? 0)>1 else{return nil};return target
        }}
        p.removedPositionIDs=removeAbsent ? (groups[.absent] ?? []).filter{!$0.joint}.map(\.id):[]
        return try ImportReconciliation.resolve(p,in:portfolio,choices:choices,preparedMatches:matches)
    }
}
public enum ImportReviewEngine {
    public static func prepare(_ raw:ImportPreview,canonical:Portfolio,ownerID:String?=nil)->ImportReviewPlan {
        let preview=ownerID.map{FamilyImport.scoped(raw,to:$0)} ?? raw
        let portfolio=ownerID.map{FamilyLedger.projection(canonical,personID:$0)} ?? canonical
        let matches=ImportReconciliation.matches(preview,in:portfolio)
        var groups:[ImportReviewGroup:[ImportReviewItem]]=[:]
        for match in matches {
            let group:ImportReviewGroup=match.needsChoice ? .attention:match.automaticID==nil ? .new:.updated
            let current=match.automaticID.flatMap{id in canonical.positions.first{$0.id==id}}
            let joint=(portfolio.family?.assignments["position:"+(match.automaticID ?? "")]?.count ?? 0)>1
            let detail=group == .attention ? "Identificação insuficiente ou mais de uma correspondência. Será preservado sem importar este item.":current.map{"Antes: \($0.marketValue.map(FinancialFormat.money) ?? "sem avaliação") · mesma posição, sem somar novamente"} ?? "Será adicionado ao patrimônio deste titular."
            groups[group,default:[]].append(item(match.incoming,group:group,target:match.automaticID,detail:detail,joint:joint))
        }
        // Missing rows only belong to the identified account/custodian and declared report scope.
        // Unknown accounts and ambiguous candidates never become deletion suggestions.
        let protected=Set(matches.flatMap{$0.candidates.map(\.id)})
        let scopes=preview.positions.filter{$0.brokerage?.accountKey != nil}
        let partial=preview.warnings.contains{let s=B3Importer.normalize($0);return s.contains("nao importad") || s.contains("quantidade invalida") || s.contains("nao reconhecid") || s.contains("valor negativo")}
        if preview.isPosition && !partial {
            for old in portfolio.positions where !protected.contains(old.id) && old.asOf<=preview.asOf {
                guard let account=old.brokerage?.accountKey,scopes.contains(where:{incoming in
                    guard incoming.brokerage?.accountKey==account,ImportReconciliation.institution(incoming.institution)==ImportReconciliation.institution(old.institution),incoming.brokerage?.market==old.brokerage?.market else{return false}
                    if preview.provider == .ubs {return incoming.brokerage?.securityKey==old.brokerage?.securityKey}
                    return preview.provider == .xp || incoming.assetClass==old.assetClass
                }) else{continue}
                let joint=(portfolio.family?.assignments["position:"+old.id]?.count ?? 0)>1
                let full=canonical.positions.first{$0.id==old.id} ?? old
                groups[.absent,default:[]].append(item(full,group:.absent,target:nil,detail:joint ? "Bem conjunto preservado. Revise uma eventual saída na visão Família.":"Não consta na conta identificada. Mantido até você confirmar a remoção em lote.",joint:joint))
            }
        }
        let previous=portfolio.imports.first{$0.id==preview.fingerprint}
        return .init(preview:preview,portfolio:portfolio,matches:matches,groups:groups,alreadyImported:(previous?.parserVersion ?? (previous == nil ? 0:1))>=preview.parserVersion,hasPreviousParser:previous != nil,removalExplanation:partial ? "Há linhas não lidas; remoções não foram sugeridas.":"Só são comparados bens deste titular na mesma instituição, conta identificada e escopo do relatório. Outras contas e instituições são preservadas.")
    }
    private static func item(_ p:Position,group:ImportReviewGroup,target:String?,detail:String,joint:Bool)->ImportReviewItem {
        .init(id:p.id,position:p,group:group,targetID:target,valueText:p.marketValue.map(FinancialFormat.money) ?? "Sem avaliação",quantityText:p.brokerage?.quantityIsReported == false ? "Quantidade não informada":"\(FinancialFormat.number(p.quantity,digits:6)) un.",detail:detail,joint:joint)
    }
}
