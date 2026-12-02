import Foundation
import SystemExtensions

/// Installs and removes the bundled driver extension (Contents/Library/SystemExtensions).
@MainActor
final class ExtensionManager: NSObject, ObservableObject {
    @Published var status = "Idle"
    @Published var busy = false

    /// The dext's bundle identifier: the app's identifier + ".Driver" (see project build settings).
    let driverIdentifier = (Bundle.main.bundleIdentifier ?? "") + ".Driver"

    func activate() {
        submit(OSSystemExtensionRequest.activationRequest(forExtensionWithIdentifier: driverIdentifier,
                                                          queue: .main),
               message: "Requesting activation…")
    }

    func deactivate() {
        submit(OSSystemExtensionRequest.deactivationRequest(forExtensionWithIdentifier: driverIdentifier,
                                                            queue: .main),
               message: "Requesting removal…")
    }

    private func submit(_ request: OSSystemExtensionRequest, message: String) {
        guard Bundle.main.bundlePath.hasPrefix("/Applications/") else {
            status = "Move the app to /Applications first: macOS only installs system extensions from there."
            return
        }
        busy = true
        status = message
        request.delegate = self
        OSSystemExtensionManager.shared.submitRequest(request)
    }
}

extension ExtensionManager: OSSystemExtensionRequestDelegate {
    nonisolated func request(_ request: OSSystemExtensionRequest,
                             actionForReplacingExtension existing: OSSystemExtensionProperties,
                             withExtension ext: OSSystemExtensionProperties) -> OSSystemExtensionRequest.ReplacementAction {
        .replace
    }

    nonisolated func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
        Task { @MainActor in
            self.status = "Approve the driver in System Settings > General > Login Items & Extensions > Driver Extensions (or Privacy & Security), then come back."
        }
    }

    nonisolated func request(_ request: OSSystemExtensionRequest,
                             didFinishWithResult result: OSSystemExtensionRequest.Result) {
        Task { @MainActor in
            self.busy = false
            switch result {
            case .completed:
                self.status = "Done. Unplug and replug the dock (or reboot) so the hub picks up the new power limits."
            case .willCompleteAfterReboot:
                self.status = "Done. Reboot to finish."
            @unknown default:
                self.status = "Finished with result \(result.rawValue)."
            }
        }
    }

    nonisolated func request(_ request: OSSystemExtensionRequest, didFailWithError error: Error) {
        Task { @MainActor in
            self.busy = false
            let nsError = error as NSError
            self.status = "Failed: \(nsError.localizedDescription) (\(nsError.domain) \(nsError.code))"
        }
    }
}
