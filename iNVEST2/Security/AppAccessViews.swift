import SwiftUI

struct AppLockedView: View {
    @Environment(AppAccessLock.self) private var access

    var body: some View {
        Screen {
            Card {
                Image(systemName: access.method.icon)
                    .font(.system(size: 36, weight: .medium))
                    .foregroundStyle(Theme.blue)
                    .accessibilityHidden(true)
                SectionHeading(title: "iNVEST bloqueado",
                               caption: "Confirme sua identidade para acessar seus dados financeiros.")
                PrimaryButton(title: access.isAuthenticating ? "Verificando…" : "Desbloquear iNVEST",
                              icon: "lock.open") {
                    Task { await access.unlock() }
                }.disabled(access.isAuthenticating)
                    .accessibilityIdentifier("app-access-unlock")
                if let problem = access.problem {
                    Text(problem).font(.subheadline).foregroundStyle(Theme.amber)
                }
            }
        }
    }
}

struct AppAccessSettingsSection: View {
    @Environment(AppAccessLock.self) private var access

    var body: some View {
        Section {
            Toggle("Bloquear com " + access.method.name, isOn: Binding(
                get: { access.isEnabled },
                set: { enabled in Task { await access.setEnabled(enabled) } }
            ))
            .disabled(access.isAuthenticating)
            .accessibilityIdentifier("app-access-setting")
            if let problem = access.problem {
                Text(problem).font(.footnote).foregroundStyle(Theme.amber)
            }
        } header: {
            Text("Segurança")
        } footer: {
            Text("Protege o acesso ao abrir o app e ao voltar de outro app. O sistema pode pedir o código do aparelho.")
        }
    }
}
