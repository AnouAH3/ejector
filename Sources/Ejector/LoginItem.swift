import Foundation
import ServiceManagement

/// Login-item support for the packaged app.
///
/// Uses `SMAppService.mainApp`, so the user can also manage it in
/// System Settings → General → Login Items. It only makes sense for a real
/// `.app` bundle; running the raw binary (or `swift run`) reports `.unsupported`.
enum LoginItem {
    enum State: Equatable {
        case unsupported
        case disabled
        case enabled
        case requiresApproval
        case failed(String)
    }

    static var isSupported: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    static func state() -> State {
        guard isSupported else { return .unsupported }
        switch SMAppService.mainApp.status {
        case .enabled:
            return .enabled
        case .requiresApproval:
            return .requiresApproval
        case .notRegistered:
            return .disabled
        case .notFound:
            // Not registered yet / not yet seen by the login-item service.
            return .disabled
        @unknown default:
            return .disabled
        }
    }

    @discardableResult
    static func setEnabled(_ enabled: Bool) -> State {
        guard isSupported else { return .unsupported }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return state()
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}
