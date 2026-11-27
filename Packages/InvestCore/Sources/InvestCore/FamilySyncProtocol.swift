import Foundation

/// Persisted, fully validated remote state. Old cursors are replayed once to obtain commit receipts.
public struct FamilySyncCursor:Codable,Sendable {
    public var latest:String?
    public var revision:Int
    public var rows:[String:FamilyEntity]
    public var verifiedOperations:[String]?
    public init(latest:String?=nil,revision:Int=0,rows:[String:FamilyEntity]=[:],verifiedOperations:[String]?=[]) {
        self.latest=latest;self.revision=revision;self.rows=rows;self.verifiedOperations=verifiedOperations
    }
    public func containsMember(_ identity:String)->Bool {
        (try? FamilyLedger.portfolio(rows).family?.people.contains{$0.cloudUserID==identity}) == true
    }
    public func confirmsMember(_ identity:String)->Bool {
        (try? FamilyLedger.portfolio(rows).family?.people.contains{$0.cloudUserID==identity && !$0.inactive}) == true
    }
}
public enum FamilySyncIssue:String,Error,LocalizedError,Sendable {
    case payload="FAM-101",checksum="FAM-102",chain="FAM-103",author="FAM-104",ledger="FAM-105",confirmation="FAM-106",admission="FAM-107"
    public var errorDescription:String? {
        let text:String
        switch self {
        case .confirmation:text="O envio ainda precisa ser confirmado pelo iCloud. As alterações continuam na fila e serão conferidas novamente."
        case .ledger:text="Não foi possível validar os dados recebidos. Confira se o iNVEST está atualizado nos dois aparelhos. A última carteira válida e as alterações pendentes foram preservadas."
        case .admission:text="Sua entrada na família ainda não foi confirmada. Tente concluir a entrada; sua carteira individual foi preservada."
        default:text="Não foi possível validar uma atualização da família. A última carteira válida e as alterações pendentes foram preservadas."
        }
        return text+" Código: "+rawValue+"."
    }
}
public enum FamilySyncReplay {
    public static func applying(_ operation:FamilyOperation,revision:Int,previous:String?,creator:String?,currentIdentity:String,currentUserAlias:String,to cursor:FamilySyncCursor)throws->FamilySyncCursor {
        guard revision==cursor.revision+1,previous==cursor.latest,!(cursor.verifiedOperations ?? []).contains(operation.id) else{throw FamilySyncIssue.chain}
        let rows:[String:FamilyEntity]
        do {rows=try operation.applying(to:cursor.rows)}catch {throw FamilySyncIssue.ledger}
        let family=try FamilyLedger.portfolio(rows).family
        guard let person=family?.people.first(where:{$0.id==operation.actorID}),let creator else{throw FamilySyncIssue.author}
        // CKCurrentUserDefaultName identifies the authenticated current user, also in a shared DB.
        // It does not grant permission to impersonate the family owner or another participant.
        let resolvedCreator=creator==currentUserAlias ? currentIdentity:creator
        guard person.cloudUserID==resolvedCreator else{throw FamilySyncIssue.author}
        var next=cursor;next.rows=rows;next.latest=operation.id;next.revision=revision
        next.verifiedOperations=(cursor.verifiedOperations ?? [])+[operation.id]
        return next
    }
    public static func unconfirmed(_ queue:[FamilyOperation],cursor:FamilySyncCursor)->[FamilyOperation] {
        let confirmed=Set(cursor.verifiedOperations ?? [])
        return queue.filter{!confirmed.contains($0.id)}
    }
}
public enum FamilyAdmission {
    /// Idempotent local preparation. Confirmation comes only from the validated remote cursor.
    public static func prepare(_ original:Portfolio,identity:String,name:String,localPortfolio:Portfolio?)throws->(portfolio:Portfolio,actorID:String) {
        guard var family=original.family,!name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{throw FamilyError.invalidMembership}
        var p=original
        if let index=family.people.firstIndex(where:{$0.cloudUserID==identity}) {
            if family.people[index].inactive {
                guard family.people.filter({!$0.inactive}).count<6 else{throw FamilyError.invalidMembership}
                family.people[index].inactive=false;p.family=family
            }
            // A retry must not import the same solo document or append the person again.
            return (p,family.people[index].id)
        }
        guard family.people.filter({!$0.inactive}).count<6 else{throw FamilyError.invalidMembership}
        let person=FamilyPerson(name:name.trimmingCharacters(in:.whitespacesAndNewlines),cloudUserID:identity)
        family.people.append(person);p.family=family
        if let localPortfolio {p=try FamilyImport.mergeIndividual(localPortfolio,into:p,personID:person.id)}
        return (p,person.id)
    }
}
