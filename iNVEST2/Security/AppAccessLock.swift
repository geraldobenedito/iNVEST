import LocalAuthentication
import Observation

@MainActor @Observable
final class AppAccessLock {
    static let shared = AppAccessLock()
    private static let preferenceKey = "iNVEST.AppAccessLock.enabled"

    private(set) var isEnabled: Bool
    private(set) var isLocked: Bool
    private(set) var problem: String?
    private var context: LAContext?
    private var promptedThisEntry = false

    private init() {
        let defaults = UserDefaults.standard
        let enabled = defaults.object(forKey: Self.preferenceKey) == nil || defaults.bool(forKey: Self.preferenceKey)
        isEnabled = enabled
        isLocked = enabled
    }

    var isAuthenticating: Bool { context != nil }

    var method: (name: String, icon: String) {
        let probe = LAContext()
        _ = probe.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
        switch probe.biometryType {
        case .faceID: return ("Face ID", "faceid")
        case .touchID: return ("Touch ID", "touchid")
        default: return ("código do aparelho", "lock")
        }
    }

    func setEnabled(_ enabled: Bool) async {
        guard enabled != isEnabled, !isLocked else { return }
        let reason = enabled ? "Confirme para proteger seu iNVEST." : "Confirme para desativar a proteção do iNVEST."
        guard await authenticate(reason) else { return }
        UserDefaults.standard.set(enabled, forKey: Self.preferenceKey)
        isEnabled = enabled
    }

    func unlock(automatically: Bool = false) async {
        guard isLocked, !isAuthenticating, !automatically || !promptedThisEntry else { return }
        promptedThisEntry = true
        if await authenticate("Desbloqueie o iNVEST para acessar seus dados financeiros.") {
            isLocked = false
        }
    }

    func didEnterBackground() {
        context?.invalidate()
        context = nil
        isLocked = isEnabled
        promptedThisEntry = false
        problem = nil
    }

    private func authenticate(_ reason: String) async -> Bool {
        guard !isAuthenticating else { return false }
        problem = nil
        let requested = LAContext()
        var error: NSError?
        guard requested.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            problem = Self.message(for: error)
            return false
        }
        context = requested
        do {
            let granted = try await requested.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            guard context === requested else { return false }
            context = nil
            if !granted { problem = Self.message(for: nil) }
            return granted
        } catch {
            guard context === requested else { return false }
            context = nil
            problem = Self.message(for: error)
            return false
        }
    }

    private static func message(for error: (any Error)?) -> String? {
        switch (error as? LAError)?.code {
        case .userCancel, .systemCancel, .appCancel: return nil
        case .passcodeNotSet: return "Ative um código de acesso nos Ajustes do aparelho e volte para desbloquear o iNVEST."
        default: return "Não foi possível confirmar sua identidade. Tente novamente."
        }
    }
}
