import SwiftUI
import InvestCore

private enum MarketSection: String, CaseIterable { case overview = "Panorama", currencies = "Câmbio e cripto", assets = "Ativos" }

struct MarketView: View {
    @Environment(InvestStore.self) private var store
    @State private var section: MarketSection = .overview
    @State private var symbol = ""
    @State private var confirmRevaluation = false
    @State private var revaluationStatus: String?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Screen {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("MERCADO EM PERSPECTIVA", systemImage: "network").font(.caption2.weight(.semibold)).tracking(1.5).foregroundStyle(Theme.blue)
                    Spacer(); if store.isRefreshingIndicators { ProgressView().controlSize(.small) }
                }
                Text("Mercado em perspectiva.").font(.title2.weight(.bold)).tracking(-0.5)
                Text("Juros, inflação e cotações. Toque em um indicador para ver a evolução e a data da fonte.").font(.subheadline).foregroundStyle(Theme.muted)
            }
            sectionPicker
            switch section {
            case .overview: overview
            case .currencies: currencies
            case .assets: assets
            }
            if !store.indicatorFailures.isEmpty && section != .assets { connectionNotice }
            sourceFooter
        }.navigationTitle("Mercado").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await store.refreshIndicators(force: true) } } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(store.isRefreshingIndicators).accessibilityLabel("Atualizar indicadores")
            } }
            .task { await store.refreshIndicators() }
            .refreshable { await store.refreshIndicators(force: true) }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: section)
    }
    private var sectionPicker: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) { ForEach(MarketSection.allCases, id: \.self) { option in sectionButton(option) } }
            VStack(alignment: .leading, spacing: 6) { ForEach(MarketSection.allCases, id: \.self) { option in sectionButton(option) } }
        }.padding(5).background(Theme.ink.opacity(0.05), in: RoundedRectangle(cornerRadius: 22))
    }
    private func sectionButton(_ option: MarketSection) -> some View {
        Button { section = option } label: {
            Text(option.rawValue).font(.caption.weight(.semibold)).padding(.horizontal, 14).padding(.vertical, 12)
                .frame(maxWidth: .infinity).foregroundStyle(section == option ? .white : Theme.muted)
                .background(section == option ? Theme.ink : .clear, in: Capsule())
        }.buttonStyle(.plain).accessibilityAddTraits(section == option ? .isSelected : [])
    }
    private var overview: some View {
        Group {
            NavigationLink { IndicatorDetailView(id: .selic) } label: { selicHero }.buttonStyle(.plain).accessibilityIdentifier("indicator-selic")
            LazyVGrid(columns: columns, spacing: 14) { ForEach([IndicatorID.cdi, .ipca12]) { tile($0) } }
            NavigationLink { IndicatorDetailView(id: .ipcaMonthly) } label: {
                HStack(spacing: 14) {
                    Image(systemName: "calendar.badge.clock").font(.title2).foregroundStyle(Theme.coral)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("A inflação no mês").font(.subheadline.bold())
                        Text(store.indicator(.ipcaMonthly)?.latest?.date.formatted(.dateTime.month(.wide).year()) ?? "Última referência publicada").font(.caption).foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    Text(store.indicator(.ipcaMonthly).flatMap { s in s.latest.map { s.formatted($0.value) } } ?? "—").font(.title3.monospacedDigit().bold())
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(Theme.muted)
                }.padding(20).background(.white, in: RoundedRectangle(cornerRadius: 22))
            }.buttonStyle(.plain)
            SectionHeading(title: "Além das fronteiras", caption: "Câmbio e cripto em reais · cotação de compra")
            currencyGrid
            NavigationLink { FundamentalsView() } label: {
                HStack(spacing: 15) {
                    Image(systemName: "viewfinder").font(.largeTitle.weight(.ultraLight)).foregroundStyle(Theme.blue)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Por dentro dos ativos").font(.headline)
                        Text("P/L, P/VP, dividend yield e mais.").font(.subheadline).foregroundStyle(Theme.muted)
                    }
                    Spacer(); Image(systemName: "arrow.up.right")
                }.padding(22).background(Theme.ice.opacity(0.40), in: RoundedRectangle(cornerRadius: 24))
            }.buttonStyle(.plain)
        }
    }
    private var selicHero: some View {
        let series = store.indicator(.selic)
        return VStack(alignment: .leading, spacing: 22) {
            HStack {
                Label("O PREÇO DO DINHEIRO", systemImage: "building.columns").font(.caption2.bold()).tracking(1.2)
                Spacer(); Image(systemName: "arrow.up.right")
            }.foregroundStyle(Theme.ice)
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Selic meta").font(.subheadline).foregroundStyle(.white.opacity(0.75))
                    Text(series.flatMap { s in s.latest.map { s.formatted($0.value) } } ?? "—")
                        .font(.system(size: 54, weight: .medium, design: .rounded)).minimumScaleFactor(0.6).lineLimit(1).monospacedDigit().contentTransition(.numericText())
                        .accessibilityIdentifier("selic-current-value")
                    Text("ao ano").font(.caption).foregroundStyle(.white.opacity(0.65))
                }
                Spacer(minLength: 12)
                if let series { IndicatorSparkline(series: series, color: Theme.ice).frame(width: 90, height: 75) }
            }
            HStack {
                Circle().fill(Theme.ice).frame(width: 5, height: 5)
                Text("Banco Central").font(.caption); Spacer()
                Text(series?.latest?.date.formatted(date: .numeric, time: .omitted) ?? (store.isRefreshingIndicators ? "Consultando fonte…" : "Sem publicação disponível"))
                    .font(.caption2).foregroundStyle(.white.opacity(0.7))
            }
        }.foregroundStyle(.white).padding(24).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.hero)
            .overlay { OrbitArtwork() }.clipShape(RoundedRectangle(cornerRadius: 28))
    }
    private var currencies: some View {
        VStack(alignment: .leading, spacing: 20) {
            SectionHeading(title: "O valor de outras moedas", caption: "Cotação de compra com o horário do provedor.")
            currencyGrid
            Card {
                Label("O horário faz parte do número", systemImage: "clock.badge.checkmark").font(.subheadline.bold())
                Text("O câmbio tem horários de negociação, e as fontes podem usar cache. Abra um indicador para ver a série histórica e a data de cada observação.").font(.subheadline).foregroundStyle(Theme.muted)
            }
        }
    }
    private var columns: [GridItem] { [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 280 : 155), spacing: 14)] }
    private var currencyGrid: some View { LazyVGrid(columns: columns, spacing: 14) { ForEach([IndicatorID.usd, .eur, .bitcoin]) { tile($0) } } }
    private func tile(_ id: IndicatorID) -> some View {
        NavigationLink { IndicatorDetailView(id: id) } label: {
            IndicatorTile(id: id, series: store.indicator(id), isLoading: store.isRefreshingIndicators, failed: store.indicatorFailures[id] != nil)
        }.buttonStyle(.plain).accessibilityIdentifier("indicator-\(id.rawValue)")
    }
    private var assets: some View {
        VStack(alignment: .leading, spacing: 20) {
            NavigationLink { FundamentalsView() } label: {
                Card {
                    Label("Analisar fundamentos", systemImage: "viewfinder").font(.title3.bold())
                    Text("Indicadores de ações e FIIs com referência e metodologia.").font(.subheadline).foregroundStyle(Theme.muted)
                    HStack { Text("Explorar ativo").font(.subheadline.bold()); Spacer(); Image(systemName: "arrow.up.right") }
                }
            }.buttonStyle(.plain).accessibilityIdentifier("open-fundamentals")
            Card {
                SectionHeading(title: "Sua lista de acompanhamento")
                HStack {
                    TextField("Ticker, ex.: PETR4", text: $symbol).textInputAutocapitalization(.characters).autocorrectionDisabled().onSubmit { addSymbol() }
                    Button { addSymbol() } label: { Image(systemName: "plus.circle.fill").font(.title2) }.accessibilityLabel("Acompanhar ativo")
                }
                if !store.portfolio.watchlist.isEmpty {
                    ScrollView(.horizontal) {
                        HStack { ForEach(store.portfolio.watchlist, id: \.self) { code in
                            Button { store.update { $0.watchlist.removeAll { $0 == code } } } label: { Label(code, systemImage: "xmark.circle").font(.caption).padding(8).background(Theme.background, in: Capsule()) }.accessibilityLabel("Remover \(code)")
                        } }
                    }
                }
                Button { Task { await store.refreshMarket() } } label: { Label(store.isRefreshing ? "Consultando…" : "Atualizar cotações", systemImage: "arrow.clockwise").font(.subheadline.bold()) }.buttonStyle(ActionSurfaceStyle()).disabled(store.isRefreshing)
            }
            Card {
                SectionHeading(
                    title: "Cotações no patrimônio",
                    caption: "Reavalia os ativos elegíveis da visão atual com preços em reais da brapi e as quantidades cadastradas."
                )
                Button {
                    confirmRevaluation = true
                } label: {
                    Label("Atualizar patrimônio com cotações", systemImage: "chart.line.uptrend.xyaxis")
                }
                .buttonStyle(ActionSurfaceStyle())
                .disabled(store.isRefreshing || !store.portfolio.positions.contains(where: \.supportsMarketValuation))
                .confirmationDialog("Atualizar patrimônio com cotações?", isPresented: $confirmRevaluation, titleVisibility: .visible) {
                    Button("Consultar e aplicar") {
                        Task { revaluationStatus = await store.revaluePositions() }
                    }
                } message: {
                    Text(store.canonicalPortfolio.family == nil
                         ? "O valor atual vai usar as últimas cotações válidas. Os extratos e o histórico de importações são preservados."
                         : "As avaliações das posições visíveis serão salvas na família. Para bens conjuntos, a mesma cotação vale para todos os titulares.")
                }
                if let revaluationStatus { Text(revaluationStatus).font(.caption).foregroundStyle(Theme.muted) }
            }
            if !store.marketQuotes.isEmpty {
                Card {
                    ForEach(store.marketQuotes) { quote in
                        NavigationLink { FundamentalsView(initialSymbol: quote.symbol) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 5) { Text(quote.symbol).font(.headline); Text(quote.timestamp.formatted(date: .numeric, time: .shortened)).font(.caption2).foregroundStyle(Theme.muted) }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 5) { Text(FinancialFormat.money(quote.price)).font(.headline); if let change = quote.changePercent { MarketChange(value: change) } }
                            }.padding(.vertical, 7)
                        }.buttonStyle(.plain)
                    }
                }
            }
            if !store.marketMessages.isEmpty { Card { ForEach(Array(store.marketMessages.enumerated()), id: \.offset) { _, message in Text(message).font(.caption).foregroundStyle(Theme.amber) } } }
            Text("PETR4, VALE3, ITUB4 e MGLU3 têm acesso de teste sem chave. Outros ativos e índices dependem do plano contratado na brapi.").font(.caption).foregroundStyle(Theme.muted)
        }
    }
    private var connectionNotice: some View {
        Card {
            Label("Algumas fontes precisam de atenção", systemImage: "wifi.exclamationmark").font(.subheadline.bold()).foregroundStyle(Theme.amber)
            ForEach(IndicatorID.allCases.filter { store.indicatorFailures[$0] != nil }) { id in Text("\(id.title): \(store.indicatorFailures[id] ?? "")").font(.caption).foregroundStyle(Theme.muted) }
            Text("Quando disponível, o último dado salvo continua visível com sua referência.").font(.caption).foregroundStyle(Theme.muted)
        }
    }
    private var sourceFooter: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Dados com origem. Decisões com contexto.", systemImage: "checkmark.shield").font(.caption.weight(.semibold))
            Text("Banco Central · AwesomeAPI · brapi. Atualização ao abrir e ao puxar a tela. Cada dado respeita a periodicidade de sua fonte.").font(.caption2).foregroundStyle(Theme.muted)
            if let attempt = store.lastIndicatorAttempt { Text("Última consulta: \(attempt.formatted(date: .numeric, time: .shortened))").font(.caption2).foregroundStyle(Theme.muted) }
        }.padding(.horizontal, 4)
    }
    private func addSymbol() {
        let code = symbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard code.range(of: "^[A-Z][A-Z0-9]{3}[0-9]{1,2}$", options: .regularExpression) != nil else { store.errorMessage = "Informe um ticker válido, como PETR4 ou HGLG11."; return }
        store.update { if !$0.watchlist.contains(code) { $0.watchlist.append(code) } }; symbol = ""
    }
}
