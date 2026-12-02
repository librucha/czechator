import AppKit
import ApplicationServices

/// The Accessibility permission, which is what lets the app see key presses at
/// all.
///
/// Note for anyone testing this: the permission is tied to the app's code
/// signature. Built with a Developer ID in the keychain that signature is
/// stable and the permission is granted once. Built without one it is ad-hoc,
/// so every `make install` produces what macOS considers a different
/// application: the permission has to be granted again after each build, and
/// the stale entry may need removing from the list by hand.
enum AccessibilityPermission {

    /// Checks without ever showing a dialog, so it is safe to call on every
    /// menu open.
    static var isGranted: Bool {
        AXIsProcessTrusted()
    }

    /// Shows the system dialog. Only ever called on the user's action — saving
    /// a configuration that needs the permission (the double-tap trigger or
    /// dictation, which both watch key presses) or the "grant" button — never
    /// at launch.
    static func request() {
        // The literal rather than `kAXTrustedCheckOptionPrompt`: the imported
        // constant is a mutable global, which strict concurrency rejects. The
        // string is the constant's documented value and does not change.
        let options = ["AXTrustedCheckOptionPrompt": true]
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    static func openSystemSettings() {
        guard
            let url = URL(
                string:
                    "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
            )
        else { return }
        NSWorkspace.shared.open(url)
    }
}
