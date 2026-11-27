import SwiftUI
import Charts
import InvestCore

struct TodayView: View {
    @Environment(InvestStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    var onOpenPortfolio: () -> Void
    var onOpenRadar: () -> Void
    var onOpenPlans: () -> Void
    @State private var showImport = false
    @State private var showEditor = false
    var body: some View {
        Screen {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.portfolio.positions.isEmpty ? "Bem-vindo ao iNVEST" : "Visão geral").font(.title2.weight(.bold)).tracking(-0.5)
                    Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.caption).foregroundStyle(Theme.muted)
                }
                Spacer()
                if !store.portfolio.positions.isEmpty && !store.isDemo { Tag(text: "Minha carteira") }
            }
            if store.portfolio.positions.isEmpty { onboarding }
            else {
                PortfolioOverview(portfolio: store.portfolio, hideValues: store.hideValues) { store.hideValues.toggle() }
                quickActions
                if typeSize.isAccessibilitySize { VStack(spacing: 12) { metrics } }
                else { HStack(spacing: 12) { metrics } }
                HStack {
                    SectionHeading(title: "Seu radar de hoje", caption: "O que merece sua atenção")
                    Spacer()
                    Button("Ver tudo", action: onOpenRadar).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.blue).frame(minHeight: 44)
                }
                ForEach(Array(RadarEngine.insights(store.portfolio).sorted { $0.priority.rawValue < $1.priority.rawValue }.prefix(2))) { InsightCard(insight: $0) }
                PortfolioCompass(portfolio: store.portfolio, hideValues: store.hideValues)
            }
            MarketPulseStrip()
            Text("Seus dados ficam neste dispositivo. Importe quando quiser, sem informar sua senha da B3.")
                .font(.caption).foregroundStyle(Theme.muted).frame(maxWidth: .infinity).multilineTextAlignment(.center)
        }
        .navigationTitle("iNVEST").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Image("BrandWordmark").resizable().scaledToFit().frame(width: 112, height: 38).accessibilityLabel("iNVEST")
            }
            ToolbarItem(placement: .topBarTrailing) { Button { showImport = true } label: { Image(systemName: "tray.and.arrow.down") }.accessibilityLabel("Importar investimentos") }
        }
        .sheet(isPresented: $showImport) { ImportView() }
        .sheet(isPresented: $showEditor) { PositionEditor() }
    }
    @ViewBuilder private var metrics: some View {
        NavigationLink { IncomeView() } label: {
            metric(title: "Proventos no mês", value: FinancialFormat.money(RadarEngine.monthlyIncome(store.portfolio)), icon: "arrow.down.left")
        }.buttonStyle(.plain).accessibilityLabel("Ver proventos")
        Button(action: onOpenPlans) {
            metric(title: "Meus planos", value: "\(store.portfolio.orders.filter { $0.status == .planned || $0.status == .submitted }.count) em aberto", icon: "checklist")
        }.buttonStyle(.plain).accessibilityLabel("Ver meus planos no Radar")
    }
    private var quickActions: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            quickAction("Importar investimentos", icon: "tray.and.arrow.down") { showImport = true }
            quickAction("Carteira", icon: "chart.pie", action: onOpenPortfolio)
            quickAction("Radar", icon: "dot.radiowaves.left.and.right", action: onOpenRadar)
        }
    }
    private func quickAction(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.title3.weight(.semibold)).frame(height: 26)
                Text(title).font(.caption.weight(.semibold))
            }.frame(maxWidth: .infinity).padding(.vertical, 16).foregroundStyle(Theme.blue)
                .background(.white, in: RoundedRectangle(cornerRadius: 20))
                .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(Theme.border, lineWidth: 1) }
        }.buttonStyle(.plain).accessibilityIdentifier("today-action-\(title)")
    }
    private var onboarding: some View {
        Card {
            Image("BrandIcon").resizable().scaledToFit().frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 18)).accessibilityHidden(true)
            SectionHeading(title: "Seus investimentos, em um só lugar.", caption: "Importe seu extrato para ver patrimônio, proventos e o que precisa de atenção.")
            PrimaryButton(title: "Importar da B3", icon: "tray.and.arrow.down") { showImport = true }
            Button("Adicionar investimento manualmente") { showEditor = true }.font(.subheadline).foregroundStyle(Theme.blue).frame(maxWidth: .infinity, minHeight: 44)
            Divider()
            Button("Explorar com dados fictícios") { store.showDemo() }.font(.subheadline.weight(.medium)).foregroundStyle(Theme.blue).frame(maxWidth: .infinity, minHeight: 44)
        }
    }
    private func metric(title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon).foregroundStyle(Theme.blue)
            Text(value).font(.headline).moneyPrivacy(store.hideValues)
            HStack { Text(title).font(.caption).foregroundStyle(Theme.muted); Spacer(minLength: 0); Image(systemName: "chevron.right").font(.caption2).foregroundStyle(Theme.blue) }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(18).background(.white, in: RoundedRectangle(cornerRadius: 22))
    }

}

struct AllocationBar: View {
    var rows: [AllocationRow]
    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 3) {
                ForEach(rows.filter { $0.currentPercent > 0 }) { row in
                    RoundedRectangle(cornerRadius: 5).fill(Theme.color(row.assetClass))
                        .frame(width: max(0, (geometry.size.width - 12) * FinancialFormat.double(row.currentPercent) / 100))
                }
            }
        }.frame(height: 16).accessibilityLabel("Distribuição por classe de ativos")
    }
}
