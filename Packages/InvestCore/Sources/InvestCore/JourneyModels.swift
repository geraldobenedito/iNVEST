import Foundation

public enum AssetPurpose:String,Codable,CaseIterable,Sendable {
    case distributes,accumulates,personal,unknown
    public var title:String {switch self {case .distributes:"Distribui renda";case .accumulates:"Acumula sem distribuição";case .personal:"Uso pessoal / custo";case .unknown:"A classificar"}}
}
public struct AssetPolicy:Codable,Identifiable,Sendable {
    public var id:String
    public var purpose:AssetPurpose
    public var participatesInPlan:Bool
    public var updatedAt:Date
    public init(id:String,purpose:AssetPurpose,participatesInPlan:Bool,updatedAt:Date=Date()) {self.id=id;self.purpose=purpose;self.participatesInPlan=participatesInPlan;self.updatedAt=updatedAt}
}
public enum ReceiptNature:String,Codable,CaseIterable,Sendable {
    case passive,active,capital,unknown
    public var title:String {switch self {case .passive:"Renda passiva / custo de ativo";case .active:"Renda ativa / despesa de vida";case .capital:"Movimentação de capital";case .unknown:"A classificar"}}
}
public struct ReceiptPolicy:Codable,Identifiable,Sendable {
    public var id:String
    public var nature:ReceiptNature
    public var assetID:String?
    public init(id:String,nature:ReceiptNature,assetID:String?) {self.id=id;self.nature=nature;self.assetID=assetID}
}
public enum CapitalFlowKind:String,Codable,CaseIterable,Sendable {
    case deposit,withdrawal,familyTransfer
    public var title:String {switch self {case .deposit:"Aporte de dinheiro novo";case .withdrawal:"Retirada de capital";case .familyTransfer:"Transferência entre familiares"}}
}
public struct CapitalFlow:Codable,Identifiable,Sendable {
    public var id:String
    public var ownerID:String?
    public var date:Date
    public var amount:Decimal
    public var kind:CapitalFlowKind
    public var sourceMovementID:String?
    public var note:String
    public init(id:String=UUID().uuidString,ownerID:String?,date:Date,amount:Decimal,kind:CapitalFlowKind,sourceMovementID:String?=nil,note:String="") {self.id=id;self.ownerID=ownerID;self.date=date;self.amount=amount;self.kind=kind;self.sourceMovementID=sourceMovementID;self.note=note}
}
public struct IncomeCoverage:Codable,Identifiable,Sendable {
    public var id:String
    public var ownerID:String?
    public var from:Date
    public var through:Date
    public var digest:String
    public var confirmedAt:Date
    public init(ownerID:String?,from:Date,through:Date,digest:String,confirmedAt:Date=Date()) {id=UUID().uuidString;self.ownerID=ownerID;self.from=from;self.through=through;self.digest=digest;self.confirmedAt=confirmedAt}
}
public struct JourneyPoint:Codable,Identifiable,Sendable {
    public var date:Date
    public var capital:Double
    public var required:Double
    public var contribution:Double
    public var incomeCapacity:Double
    public var id:Date {date}
    public init(date:Date,capital:Double,required:Double,contribution:Double,incomeCapacity:Double) {self.date=date;self.capital=capital;self.required=required;self.contribution=contribution;self.incomeCapacity=incomeCapacity}
}
public struct PlanBaseline:Codable,Identifiable,Sendable {
    public var id:String
    public var date:Date
    public var planFingerprint:String
    public var points:[JourneyPoint]
    public var incomeGoal:Decimal
    public var desiredDate:Date
    public var referenceCapital:Double
    public init(fingerprint:String,report:JourneyProjection,date:Date) {id=UUID().uuidString;self.date=date;planFingerprint=fingerprint;points=report.points;incomeGoal=report.incomeGoal;desiredDate=report.desiredDate;referenceCapital=report.capitalNow}
}
public struct JourneyState:Codable,Sendable {
    public var assets:[AssetPolicy]=[]
    public var receipts:[ReceiptPolicy]=[]
    public var coverage:[IncomeCoverage]=[]
    public var contributions:[CapitalFlow]=[]
    public var baselines:[PlanBaseline]=[]
    public init() {}
}
extension Portfolio {
    public var journeyState:JourneyState {get {journey ?? JourneyState()}set{journey=newValue}}
}
public struct JourneyAsset:Identifiable,Sendable {
    public var id:String
    public var name:String
    public var value:Decimal?
    public var asOf:Date?
    public var purpose:AssetPurpose
    public var isSuggested:Bool
    public var participatesInPlan:Bool
    public var isFinancial:Bool
    public var isCash:Bool
}
public struct IncomeReceipt:Identifiable,Sendable {
    public var id:String
    public var name:String
    public var detail:String
    public var date:Date
    public var amount:Decimal?
    public var nature:ReceiptNature
    public var assetID:String?
    public var isExpense:Bool
    public var received:Bool
    public var recurring:Bool
    public var ownerIDs:[String]
}
public extension IncomeReceipt {
    var isRentalReceipt: Bool { !isExpense && nature == .passive && assetID?.hasPrefix("property:") == true }
}

public struct RealizedIncomePeriod: Identifiable, Sendable {
    public var id: Date { start }
    public let start: Date
    public let net: Decimal?
    public let otherNet: Decimal?
    public let rentReceived: Decimal?
    public let rentEstimate: Decimal?
}

public struct WealthSummary:Sendable {
    public var assets:[JourneyAsset]
    public var knownGross:Decimal
    public var debt:Decimal
    public var knownNet:Decimal {knownGross-debt}
    public var isPartial:Bool
    public var productiveBase:Decimal {assets.filter{$0.purpose == .distributes}.compactMap(\.value).reduce(0,+)}
    public func value(_ purpose:AssetPurpose)->Decimal {assets.filter{$0.purpose==purpose}.compactMap(\.value).reduce(0,+)}
    public func percent(_ purpose:AssetPurpose)->Decimal? {knownGross>0 ? value(purpose)/knownGross*100:nil}
}
public struct IncomeSummary:Sendable {
    public var month:Decimal
    public var costs:Decimal
    public var trailing12:Decimal
    public var monthRate:Decimal?
    public var annualRate:Decimal?
    public var monthComplete:Bool
    public var trailingComplete:Bool
    public var unlinked:Int
    public var unknownAmounts:Int
    public var unknownNature:Int
    public var monthlyRateAmount:Decimal
    public var annualRateAmount:Decimal
    public var annualStart:Date
    public var annualEnd:Date
}
public enum JourneyActionDestination:String,Sendable {case importData,configurePlan,contribution,classification,coverage,allocation,maturity,plan,receipts}
public struct JourneyAction:Identifiable,Sendable {
    public var id:String
    public var title:String
    public var detail:String
    public var button:String
    public var destination:JourneyActionDestination
    public init(id:String,title:String,detail:String,button:String,destination:JourneyActionDestination) {self.id=id;self.title=title;self.detail=detail;self.button=button;self.destination=destination}
}
public struct JourneyDashboard:Sendable {
    public var wealth:WealthSummary
    public var income:IncomeSummary
    public var passive:PassiveIncomeOverview
    public var receipts:[IncomeReceipt]
    public var projection:JourneyProjection?
    public var baseline:PlanBaseline?
    public var monthContribution:Decimal
    public var yearContribution:Decimal
    public var monthTarget:Decimal
    public var yearTarget:Decimal
    public var actions:[JourneyAction]
    public var issues:[String]
    public var now:Date
}

extension JourneyState {
    public func validate(family:FamilyMetadata?) throws {
        func unique(_ ids:[String])->Bool {ids.allSatisfy{!$0.isEmpty} && Set(ids).count==ids.count}
        func owner(_ id:String?)->Bool {family.map{f in f.people.contains{$0.id==id}} ?? (id==nil)}
        guard unique(assets.map(\.id)),unique(receipts.map(\.id)),unique(coverage.map(\.id)),unique(contributions.map(\.id)),unique(baselines.map(\.id)),
              coverage.allSatisfy({$0.from<=$0.through && !$0.digest.isEmpty && owner($0.ownerID)}),
              contributions.allSatisfy({$0.amount>0 && owner($0.ownerID)}),
              baselines.allSatisfy({$0.referenceCapital.isFinite && $0.referenceCapital>=0 && !$0.planFingerprint.isEmpty && $0.points.allSatisfy{$0.capital.isFinite && $0.required.isFinite && $0.contribution.isFinite && $0.incomeCapacity.isFinite}}) else {throw ImportFailure.invalidFile}
    }
}
