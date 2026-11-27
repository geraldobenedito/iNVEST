import SwiftUI
import Charts
import InvestCore

enum IncomeChartMetric:String,CaseIterable {case value="Patrimônio",income="Renda mensal"}
extension Theme {
    static func incomeColor(_ kind:IncomeAssetKind)->Color {
        switch kind {case .stocks:blue;case .fiis:Color(hex:0x007F99);case .properties:midnight;case .fixedIncome:Color(hex:0x6654CF);case .international:Color(hex:0x2F7BC6);case .funds:Color(hex:0x4B657B);case .pension:Color(hex:0x286965);case .other:muted}
    }
}
struct IncomeAssetCharts:View {
    let data:IncomeAssetBreakdown
    let hideValues:Bool
    @Binding var selectedKind:IncomeAssetKind?
    @State private var metric:IncomeChartMetric = .value
    @State private var angle:Double?
    @State private var barTitle:String?
    private var chartGroups:[IncomeAssetGroup] {data.groups.filter{metric == .value ? $0.knownValue>0:$0.monthlyIncome != nil}}
    private func amount(_ group:IncomeAssetGroup)->Decimal {metric == .value ? group.knownValue:group.monthlyIncome ?? 0}
    private func share(_ group:IncomeAssetGroup)->Decimal? {metric == .value ? data.valueShare(group):data.incomeShare(group)}
    var body:some View {
        Card {
            SectionHeading(title:"Sua renda, por tipo de bem",caption:"Compare a base de patrimônio com a contribuição de cada tipo para a renda.")
            Picker("Comparação do gráfico",selection:$metric) {ForEach(IncomeChartMetric.allCases,id:\.self){Text($0.rawValue).tag($0)}}.pickerStyle(.segmented).accessibilityIdentifier("income-chart-metric")
            if hideValues {
                Label("Gráficos ocultos enquanto seus valores estão protegidos",systemImage:"eye.slash").font(.subheadline).foregroundStyle(Theme.muted).frame(minHeight:120)
            } else if chartGroups.isEmpty {
                Text(metric == .value ? "Ainda não há valores positivos avaliados para desenhar a distribuição.":"Ainda não há renda mensal estimada para os bens desta seleção. Dados ausentes não são tratados como zero.").font(.subheadline).foregroundStyle(Theme.muted).frame(minHeight:100).accessibilityIdentifier("income-chart-empty")
            } else if metric == .value {wealthChart}
            else {incomeChart}
            Text(metric == .value ? "Participação no valor bruto avaliado, antes das dívidas. Toque em um tipo para filtrar os bens.":"R$ por mês · renda bruta estimada dos bens vinculados, antes dos custos. Não representa rentabilidade. Toque em um tipo para ver seus bens.").font(.caption).foregroundStyle(Theme.muted)
            if metric == .value && data.unvaluedCount>0 {Label("Distribuição parcial: \(data.unvaluedCount) bem(ns) sem avaliação",systemImage:"exclamationmark.triangle").font(.caption).foregroundStyle(Theme.amber)}
            if metric == .income && data.incomeIsPartial {Label("Renda parcial: há histórico incompleto ou valores a conferir",systemImage:"exclamationmark.triangle").font(.caption).foregroundStyle(Theme.amber)}
            VStack(spacing:8) {
                ForEach(data.groups) {group in
                    Button {selectedKind=selectedKind==group.kind ? nil:group.kind;angle=nil} label: {
                        HStack(alignment:.top,spacing:10) {
                            Image(systemName:group.kind.icon).foregroundStyle(Theme.incomeColor(group.kind)).frame(width:24)
                            Text(group.kind.title).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink).fixedSize(horizontal:false,vertical:true)
                            if selectedKind==group.kind {Image(systemName:"checkmark.circle.fill").font(.caption).foregroundStyle(Theme.blue)}
                            Spacer(minLength:4)
                            VStack(alignment:.trailing,spacing:3) {
                                Text(metric == .income && group.monthlyIncome==nil ? (group.missingIncomeCount>0 ? "A conferir":"Sem estimativa"):metric == .value && !group.hasKnownValue ? "Sem avaliação":FinancialFormat.money(amount(group))).font(.subheadline.bold())
                                if let share=share(group) {Text("\(FinancialFormat.number(share,digits:1))% do total conhecido").font(.caption).foregroundStyle(Theme.muted)}
                            }.foregroundStyle(Theme.ink).fixedSize(horizontal:false,vertical:true).moneyPrivacy(hideValues)
                        }.frame(maxWidth:.infinity,minHeight:44,alignment:.leading)
                            .padding(12)
                            .background(selectedKind==group.kind ? Theme.ice:Theme.background.opacity(0.55),in:RoundedRectangle(cornerRadius:12))
                            .overlay {RoundedRectangle(cornerRadius:12).strokeBorder(selectedKind==group.kind ? Theme.blue:Theme.border)}
                            .contentShape(RoundedRectangle(cornerRadius:12))
                    }.buttonStyle(.plain).accessibilityIdentifier("income-type-"+group.kind.rawValue).accessibilityValue(selectedKind==group.kind ? "Selecionado":"")
                }
            }
        }.onChange(of:metric){_,_ in angle=nil;barTitle=nil}
    }
    private var wealthChart:some View {
        Chart(chartGroups) {group in
            SectorMark(angle:.value("Patrimônio avaliado",FinancialFormat.double(group.knownValue)),innerRadius:.ratio(0.70),angularInset:2)
                .cornerRadius(3).foregroundStyle(Theme.incomeColor(group.kind).opacity(selectedKind==nil || selectedKind==group.kind ? 1:0.25))
                .accessibilityLabel(group.kind.title).accessibilityValue("\(FinancialFormat.money(group.knownValue)), \(share(group).map{FinancialFormat.number($0,digits:1)} ?? "0") por cento do valor conhecido")
        }.chartAngleSelection(value:$angle).chartLegend(.hidden).frame(height:190).accessibilityIdentifier("income-wealth-chart")
            .chartBackground {_ in
                VStack(spacing:4) {
                    Text(selectedKind?.title ?? "Patrimônio").font(.subheadline.bold())
                    Text(selectedKind.flatMap{kind in data.groups.first{$0.kind==kind}}.flatMap{data.valueShare($0)}.map{FinancialFormat.number($0,digits:1)+"%"} ?? "por tipo").font(.title3.bold()).foregroundStyle(Theme.blue)
                }.frame(maxWidth:130).multilineTextAlignment(.center).accessibilityHidden(true)
            }.onChange(of:angle){_,value in
                guard let value else{return};var total=0.0
                for group in chartGroups {total += FinancialFormat.double(group.knownValue);if value<total {selectedKind=group.kind;return}}
            }
    }
    private var incomeChart:some View {
        Chart(chartGroups) {group in
            BarMark(x:.value("Renda mensal estimada",FinancialFormat.double(group.monthlyIncome ?? 0)),y:.value("Tipo",group.kind.title))
                .cornerRadius(4).foregroundStyle(Theme.incomeColor(group.kind).opacity(selectedKind==nil || selectedKind==group.kind ? 1:0.25))
                .accessibilityLabel(group.kind.title).accessibilityValue(FinancialFormat.money(group.monthlyIncome ?? 0)+" por mês"+(group.incomeIsPartial ? ", parcial":""))
        }.chartYScale(domain:chartGroups.map{ $0.kind.title }).chartLegend(.hidden)
            .chartYAxis {AxisMarks(position:.leading) {value in
                AxisValueLabel(centered:true) {if let title=value.as(String.self){Text(title).font(.caption).foregroundStyle(Theme.ink)}}
            }}
            .chartYSelection(value:$barTitle).onChange(of:barTitle){_,title in if let title {selectedKind=data.groups.first{$0.kind.title==title}?.kind}}
            .chartXAxis{AxisMarks {value in AxisGridLine();AxisValueLabel {if let n=value.as(Double.self){Text(n,format:.number.notation(.compactName)).font(.caption)}}}}
            .frame(height:CGFloat(max(150,chartGroups.count*42))).accessibilityIdentifier("income-monthly-chart")
    }
}
