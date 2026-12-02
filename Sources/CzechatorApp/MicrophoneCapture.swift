import AVFoundation
import CzechatorCore
import Foundation

/// The microphone, through `AVAudioEngine`. Open only between `start` and
/// `stop`; the system's orange indicator is the user's proof of that.
@MainActor
final class MicrophoneCapture: AudioCapture {
    /// A fresh engine per recording: the input node's format follows the
    /// current input device, and an engine kept across a device change (AirPods
    /// connecting) would hand the tap a stale format, which AVFoundation
    /// answers with an exception rather than an error.
    private var engine: AVAudioEngine?

    func start(_ onChunk: @escaping @Sendable (AudioChunk) -> Void) throws {
        stop()
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw TranscriptionFailure.microphoneDenied
        }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        // No input device at all (a Mac mini with nothing plugged in).
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw TranscriptionFailure.recognitionFailed
        }
        input.installTap(onBus: 0, bufferSize: 4096, format: format, block: Self.tap(onChunk))
        self.engine = engine
        do {
            try engine.start()
        } catch {
            stop()
            throw TranscriptionFailure.recognitionFailed
        }
    }

    /// Safe when not running. Removing the tap and stopping the engine is what
    /// releases the microphone and turns the indicator off.
    func stop() {
        guard let engine else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        self.engine = nil
    }

    /// Built outside the main actor on purpose: the block runs on the audio
    /// thread, and a closure formed in a main-actor method would carry that
    /// isolation with it and trap there.
    nonisolated private static func tap(
        _ onChunk: @escaping @Sendable (AudioChunk) -> Void
    ) -> AVAudioNodeTapBlock {
        { buffer, _ in
            guard let channel = buffer.floatChannelData?[0] else { return }
            // Channel 0 only. `stride` is 1 for the usual deinterleaved
            // layout and the channel count for an interleaved one.
            let stride = buffer.stride
            let samples = (0..<Int(buffer.frameLength)).map { channel[$0 * stride] }
            onChunk(AudioChunk(samples: samples, sampleRate: buffer.format.sampleRate))
        }
    }
}
