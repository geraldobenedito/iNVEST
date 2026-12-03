import StoreKit
import SwiftUI

struct SubscriptionView: View {
    @Environment(InvestStore.self) private var store
    @Environment(SubscriptionStore.self) private var subscription
    @State private var showManagement = false

    static let privacyURL = URL(string: "https://invest-patrimonio-renda.geraldobenedito.chatgpt.site/privacidade/")!
    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

    var body: some View {
        Screen {
            VStack(alignment: .leading, spacing: 12) {
                Label("iNVEST Anual", systemImage: "chart.line.uptrend.xyaxis")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.cyan)
                Text("Acompanhe seu caminho para viver de renda.").font(.largeTitle.bold())
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(23)
            .foregroundStyle(.white).background(Theme.hero, in: RoundedRectangle(cornerRadius: 26))

            Card {
                if subscription.hasAccess {
                    Label("Assinatura ativa", systemImage: "checkmark.circle.fill").font(.headline)
                    Text("Acompanhe o período vigente, as renovações e o cancelamento na sua Conta Apple.")
                        .font(.subheadline).foregroundStyle(Theme.muted)
                } else {
                    offer
                }
                if let message = subscription.message {
                    Text(message).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("subscription-message")
                }
            }

            Card {
                Button { Task { await subscription.restore() } } label: {
                    Label("Restaurar compras", systemImage: "arrow.clockwise")
                }.buttonStyle(ActionSurfaceStyle()).disabled(subscription.busy)
                Button { showManagement = true } label: {
                    Label("Gerenciar assinatura", systemImage: "creditcard")
                }.buttonStyle(ActionSurfaceStyle()).disabled(subscription.busy)
            }

            Card {
                SectionHeading(title: "Acesso completo ao iNVEST", caption: nil)
                Label("Patrimônio, importações e extrato de rendimentos", systemImage: "chart.pie")
                Label("Plano de renda, projeções e simulador", systemImage: "scope")
                Label("Radar e acompanhamento em família", systemImage: "person.2")
            }.font(.subheadline)

            Card {
                Link("Política de privacidade", destination: Self.privacyURL).buttonStyle(ActionSurfaceStyle())
                Link("Termos de uso da App Store", destination: Self.termsURL).buttonStyle(ActionSurfaceStyle())
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !subscription.hasAccess {
                NavigationLink { SubscriptionArchiveView() } label: {
                    Label("Consultar e exportar meus dados", systemImage: "archivebox")
                }
                .buttonStyle(ActionSurfaceStyle())
                .accessibilityIdentifier("subscription-archive")
                .frame(maxWidth: 720)
                .padding(.horizontal, 20).padding(.vertical, 8)
                .frame(maxWidth: .infinity).background(Theme.background)
            }
        }
        .navigationTitle("Assinatura").navigationBarTitleDisplayMode(.inline)
        .manageSubscriptionsSheet(isPresented: $showManagement)
        .onChange(of: showManagement) { _, presented in
            if !presented {
                Task {
                    await subscription.refreshAccess()
                    if !subscription.hasAccess { await subscription.loadCatalog() }
                }
            }
        }
        .task {
            if !subscription.hasAccess { await subscription.loadCatalog() }
        }
    }

    @ViewBuilder private var offer: some View {
        switch subscription.catalog {
        case .idle, .loading:
            ProgressView("Consultando a assinatura na App Store…").frame(maxWidth: .infinity, alignment: .leading)
        case .unavailable:
            SectionHeading(title: "Assinatura indisponível", caption: "A App Store ainda não retornou uma oferta válida. Tente novamente.")
            Button("Consultar novamente") { Task { await subscription.loadCatalog() } }.buttonStyle(ActionSurfaceStyle())
        case .ready(let product, let trial):
            SectionHeading(title: trial == .eligible ? "1 mês grátis" : "Assinatura anual", caption: nil)
            Text(product.displayPrice + " por ano").font(.title2.bold()).accessibilityIdentifier("subscription-price")
            switch trial {
            case .eligible:
                Text("A primeira cobrança ocorre ao fim do mês grátis. Depois, a assinatura é renovada anualmente até ser cancelada.")
                    .font(.subheadline).foregroundStyle(Theme.muted)
                Text("Para evitar a renovação do teste, cancele pela Conta Apple com pelo menos 24 horas de antecedência.")
                    .font(.footnote).foregroundStyle(Theme.muted)
            case .ineligible:
                Text("A cobrança é feita ao confirmar a assinatura. A renovação é anual até o cancelamento.")
                    .font(.subheadline).foregroundStyle(Theme.muted)
            case .unconfirmed:
                Text("A App Store confirma se você tem direito ao mês grátis e informa quando será a primeira cobrança antes de concluir a assinatura.")
                    .font(.subheadline).foregroundStyle(Theme.muted)
            }
            let title = switch trial {
            case .eligible: "Começar mês grátis"
            case .ineligible: "Assinar por " + product.displayPrice
            case .unconfirmed: "Conferir oferta na App Store"
            }
            PrimaryButton(title: subscription.busy ? "Aguarde…" : title, icon: "checkmark.circle") {
                Task { await subscription.purchase() }
            }.disabled(subscription.busy).accessibilityIdentifier("subscription-purchase")
        }
    }
}
