import Foundation

public struct PositionMatch:Identifiable,Sendable {
    public var id:String {incoming.id}
    public var incoming:Position
    public var candidates:[Position]
    public var automaticID:String?
    public var needsChoice:Bool {automaticID==nil && !candidates.isEmpty}
}
/// Reconcile only within the explicitly selected owner's portfolio.
/// "new" must be an explicit choice when an existing holding could represent the same asset.
public enum ImportReconciliation {
    public static let newPosition="__new_position__"
    public static func institution(_ value:String)->String {
        let n=B3Importer.normalize(value)
        if n=="xp" || n.hasPrefix("xp invest") {return "xp"}
        if n=="ubs" || n.hasPrefix("ubs ") {return "ubs"}
        return n
    }
    static func security(_ p:Position)->String {
        let name=B3Importer.normalize(p.name+" "+p.symbol)
        if p.assetClass == .fixedIncome,let maturity=p.maturity {
            let type:String
            if name.contains("ntn-b principal") || name.contains("ntnb principal") {type="ntnb-principal"}
            else if name.contains("ntn-f") || name.contains("juros semestrais") && name.contains("prefixado") {type="ntnf"}
            else if name.contains("ntn-b") || name.contains("juros semestrais") && name.contains("ipca") {type="ntnb"}
            else if name.hasPrefix("lft ") || name.contains("tesouro selic") {type="lft"}
            else if name.hasPrefix("ltn ") || name.contains("tesouro prefixado") {type="ltn"}
            else if name.contains("tesouro ipca") {type="ntnb-principal"}
            else {type=""}
            if !type.isEmpty {return type+"|"+String(MarketClient.brazilCalendar.startOfDay(for:maturity).timeIntervalSince1970)}
        }
        return p.symbol.uppercased()
    }
    private struct Identity {
        var position:Position
        var institution:String
        var security:String
        var listed:Bool
        var treasury:Bool {security.contains("|") && ["ntnf|","ntnb|","ntnb-principal|","lft|","ltn|"].contains(where:security.hasPrefix)}
        init(_ p:Position) {position=p;institution=ImportReconciliation.institution(p.institution);security=ImportReconciliation.security(p);listed=p.isListed && p.assetClass != .fixedIncome}
    }
    public static func matches(_ preview:ImportPreview,in portfolio:Portfolio)->[PositionMatch] {
        // Normalize once per position, never once per pair or once per rendered row.
        let existing=portfolio.positions.map(Identity.init)
        var result=preview.positions.map { incoming in
            let a=Identity(incoming)
            let candidates=existing.filter { b in
                if b.position.id==incoming.id {return true}
                guard a.institution==b.institution || a.institution=="b3" || b.institution=="b3" || b.institution=="manual" else{return false}
                if let x=incoming.brokerage?.market,let y=b.position.brokerage?.market,x != y {return false}
                // Two explicit, different accounts represent separate holdings.
                if let x=incoming.brokerage?.accountKey,let y=b.position.brokerage?.accountKey,x != y {return false}
                if !a.listed,!b.listed,!a.treasury,!b.treasury,
                   let x=incoming.brokerage,let y=b.position.brokerage,x.provider == .xp,y.provider == .xp,x.securityKey != y.securityKey {return false}
                if a.security==b.security {return true}
                if incoming.assetClass == .fixedIncome,b.position.assetClass == .fixedIncome,!a.listed,!b.listed {
                    return incoming.maturity==nil || b.position.maturity==nil || MarketClient.brazilCalendar.isDate(incoming.maturity!,inSameDayAs:b.position.maturity!)
                }
                return false
            }
            var automatic:String?
            let exact=candidates.filter{$0.position.id==incoming.id && incoming.brokerage?.provider != .ubs}
            if exact.count==1 {automatic=exact[0].position.id}
            else if candidates.count==1,let b=candidates.first {
                let accountMatches=incoming.brokerage?.accountKey != nil && incoming.brokerage?.accountKey==b.position.brokerage?.accountKey
                let sameSecurity=a.security==b.security
                let sameInstitution=a.institution==b.institution
                // One listed instrument, one custodian, one owner: B3 ↔ broker needs no manual link.
                // Private debt without an issue identity and generic custodians remain ambiguous.
                if sameSecurity && sameInstitution && (accountMatches || a.listed && b.listed || a.treasury && b.treasury) {automatic=b.position.id}
            }
            return PositionMatch(incoming:incoming,candidates:candidates.map(\.position),automaticID:automatic)
        }
        let duplicates=Set(Dictionary(grouping:result.compactMap(\.automaticID),by:{$0}).filter{$0.value.count>1}.keys)
        for i in result.indices where result[i].automaticID.map(duplicates.contains)==true {result[i].automaticID=nil}
        return result
    }
    public static func resolve(_ preview:ImportPreview,in portfolio:Portfolio,choices:[String:String]=[:],preparedMatches:[PositionMatch]?=nil)throws->ImportPreview {
        var p=preview;var targets=Set<String>()
        let matches=preparedMatches ?? matches(preview,in:portfolio)
        let selected=Set(preview.positions.map(\.id))
        p.positions=try matches.filter{selected.contains($0.id)}.map {match in
            var incoming=match.incoming
            let choice=choices[incoming.id] ?? match.automaticID
            if match.needsChoice && choice==nil {throw BrokerImportError.needsReconciliation}
            if let choice,choice != newPosition {
                guard let existing=match.candidates.first(where:{$0.id==choice}) else{throw BrokerImportError.needsReconciliation}
                if (portfolio.family?.assignments["position:"+existing.id]?.count ?? 0)>1,!preview.confirmedJointPositions.contains(existing.id) {throw BrokerImportError.jointHolding}
                guard targets.insert(existing.id).inserted else{throw BrokerImportError.duplicateTarget}
                incoming.id=existing.id;incoming.importIdentity=existing.importIdentity ?? existing.id
                incoming.institution=existing.institution
                // A position report lacking cost information must not erase reviewed BRL acquisition cost.
                if incoming.costBasis==nil && incoming.quantity==existing.quantity && (portfolio.family?.assignments["position:"+existing.id]?.count ?? 0)<=1 {incoming.costBasis=existing.costBasis}
                if incoming.brokerage==nil {incoming.brokerage=existing.brokerage;incoming.brokerage?.quantityIsReported=true}
                incoming.retainNewerQuote(from: existing)
            } else {
                guard targets.insert(incoming.id).inserted else{throw BrokerImportError.duplicateTarget}
                if portfolio.positions.contains(where:{$0.id==incoming.id}) {throw BrokerImportError.duplicateTarget}
            }
            return incoming
        }
        p.mergesPositions=true;p.requiresReconciliation=false
        return p
    }
}
