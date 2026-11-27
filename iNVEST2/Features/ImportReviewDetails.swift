import SwiftUI
import InvestCore

/// Display-only row: no store reads, family projection, matching or formatter construction.
struct ImportReviewRow:View {
    let item:ImportReviewItem
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            HStack(alignment:.top,spacing:12) {
                VStack(alignment:.leading,spacing:4) {Text(item.position.symbol).font(.subheadline.bold());Text(item.position.institution).font(.caption).foregroundStyle(Theme.muted)}
                Spacer(minLength:4)
                VStack(alignment:.trailing,spacing:4) {Text(item.valueText).font(.subheadline.bold());Text(item.quantityText).font(.caption).foregroundStyle(Theme.muted)}
            }
            if item.joint {Label("Bem adquirido em conjunto",systemImage:"person.2").font(.caption).foregroundStyle(Theme.blue)}
            Text(item.detail).font(.caption).foregroundStyle(Theme.muted).fixedSize(horizontal:false,vertical:true)
        }.padding(.vertical,4)
    }
}
struct ImportResolutionItem:Identifiable {var match:PositionMatch;var id:String {match.id}}
struct ImportResolutionView:View {
    @Environment(\.dismiss) private var dismiss
    let match:PositionMatch
    let current:String?
    let choose:(String?)->Void
    var body:some View {
        NavigationStack {
            List {
                Section {
                    Text(match.incoming.symbol).font(.headline)
                    Text("Só associe o mesmo instrumento, conta e titular. Preço e quantidade iguais não são prova de correspondência.").font(.subheadline).foregroundStyle(Theme.muted)
                }
                Section("Correspondências possíveis") {
                    ForEach(match.candidates) {existing in
                        Button {choose(existing.id);dismiss()} label: {
                            VStack(alignment:.leading,spacing:6) {Text("Atualizar \(existing.symbol)").font(.headline);Text("\(existing.institution) · \(existing.marketValue.map(FinancialFormat.money) ?? "sem avaliação")").font(.subheadline).foregroundStyle(Theme.muted);if current==existing.id {Label("Selecionado",systemImage:"checkmark.circle").font(.caption)}}.padding(.vertical,6)
                        }
                    }
                }
                Section {
                    Button("É outro investimento: adicionar separadamente") {choose(ImportReconciliation.newPosition);dismiss()}.frame(minHeight:44)
                    Button("Deixar fora desta importação") {choose(nil);dismiss()}.frame(minHeight:44)
                }
            }.navigationTitle("Conferir identificação").navigationBarTitleDisplayMode(.inline)
                .toolbar{ToolbarItem(placement:.cancellationAction){Button("Fechar"){dismiss()}}}
        }
    }
}

#if DEBUG
enum ImportReviewFixture {
    static let date=B3Importer.parseDate("26/11/2026")!
    static func position(_ i:Int)->Position {
        var p=Position(id:"existing-\(i)",symbol:String(format:"T%03d3",i),name:"Ativo fictício \(i)",institution:"XP INVESTIMENTOS CCTVM S/A",assetClass:.brazilStocks,quantity:10,marketValue:100,asOf:date)
        p.brokerage=BrokerHolding(provider:.b3,accountKey:"demo-account",securityKey:p.symbol)
        return p
    }
    static func portfolio(family:Bool)->Portfolio {
        var p=Portfolio();p.positions=(0..<53).map(position)
        var ubs=position(99);ubs.id="ubs-kept";ubs.institution="UBS";ubs.brokerage?.accountKey="other-account";p.positions.append(ubs)
        if family {
            let ana=FamilyPerson(id:"ui-ana",name:"Ana",cloudUserID:"ui-family-owner"),bruno=FamilyPerson(id:"ui-bruno",name:"Bruno",cloudUserID:"ui-guest")
            p.family=FamilyMetadata(id:"ui-family",name:"Família de exemplo",principal:ana);p.family?.people.append(bruno)
            try? FamilyLedger.assignUnowned(&p,to:ana.id)
            var other=position(101);other.id="bruno-kept";p.positions.append(other);p.family?.assignments["position:"+other.id]=[.init(bruno.id,100)]
        }
        return p
    }
    static var preview:ImportPreview {
        var rows=(0..<50).map {i in var p=position(i);p.id="xp-incoming-\(i)";p.institution="XP Investimentos";p.marketValue=120;p.brokerage?.provider = .xp;return p}
        rows += (60..<64).map {i in var p=position(i);p.id="new-\(i)";p.institution="XP Investimentos";return p}
        var result=ImportPreview(fingerprint:"ui-grouped-import-215",filename:"XP de demonstração.xlsx",positions:rows,movements:[],warnings:[],sheets:["Posição"],asOf:date,isPosition:true)
        result.provider = .xp;result.mergesPositions=true;result.requiresReconciliation=true
        return result
    }
}
#endif
