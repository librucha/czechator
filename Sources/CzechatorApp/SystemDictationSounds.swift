import AppKit

/// The system's own short sounds. The start sound is the "speak now" signal:
/// the microphone opens only after the hold is confirmed, so without it the
/// first words would be spoken into nothing.
@MainActor
struct SystemDictationSounds: DictationSounds {
    func playStart() { NSSound(named: "Tink")?.play() }
    func playEnd() { NSSound(named: "Pop")?.play() }
}
