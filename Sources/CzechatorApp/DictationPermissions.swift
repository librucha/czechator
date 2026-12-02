import AVFoundation
import Speech

enum PermissionState: Equatable {
    case granted, denied, notDetermined
}

/// The two permissions dictation needs: the microphone and speech
/// recognition. Asked for whenever dictation is set up enabled: after saving
/// the settings with it on, or at launch and on reload when the config already
/// enables it and the permission was never answered. Never while it is off.
enum DictationPermissions {

    static var microphone: PermissionState {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return .granted
        case .notDetermined: return .notDetermined
        default: return .denied
        }
    }

    static var speech: PermissionState {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return .granted
        case .notDetermined: return .notDetermined
        default: return .denied
        }
    }

    /// Shows the system dialog for whichever permission has not been decided
    /// yet; one already denied is left alone, since only System Settings can
    /// change it. True when both end up granted.
    static func request() async -> Bool {
        if microphone == .notDetermined {
            _ = await AVCaptureDevice.requestAccess(for: .audio)
        }
        if speech == .notDetermined {
            await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { _ in continuation.resume() }
            }
        }
        return microphone == .granted && speech == .granted
    }
}
