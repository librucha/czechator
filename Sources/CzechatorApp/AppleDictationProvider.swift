import AVFoundation
import CzechatorCore
import Foundation
import Speech
import Synchronization
import os

/// On-device dictation through `DictationTranscriber` (macOS 26+), with
/// punctuation. Streams: the analyzer transcribes while the key is held and
/// `finish()` only completes the last stretch.
///
/// Every Speech error becomes `TranscriptionFailure.recognitionFailed`; the
/// system's error text never reaches a notification.
@available(macOS 26, *)
struct AppleDictationProvider: SpeechToTextProvider {
    /// Bounds on the two calls the controller waits for. Without them a Speech
    /// call that never returns would leave the controller in `.starting` or
    /// `.finishing` for good, and dictation would be dead until relaunch.
    static let startLimit: Duration = .seconds(10)
    static let finishLimit: Duration = .seconds(30)

    func prepare(locale: Locale) async throws {
        let transcriber = try await Self.transcriber(for: locale)
        do {
            if let request = try await AssetInventory.assetInstallationRequest(
                supporting: [transcriber])
            {
                try await request.downloadAndInstall()
            }
        } catch {
            throw TranscriptionFailure.recognitionFailed
        }
    }

    func start(locale: Locale) async throws -> any TranscriptionSession {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .denied, .restricted: throw TranscriptionFailure.speechRecognitionDenied
        default: break
        }
        let session = AppleDictationSession(finishLimit: Self.finishLimit)
        try await withDeadline(Self.startLimit, onTimeout: { session.cancel() }) {
            try await session.open(locale: locale)
        }
        return session
    }

    static func transcriber(for locale: Locale) async throws -> DictationTranscriber {
        guard let supported = await DictationTranscriber.supportedLocale(equivalentTo: locale)
        else { throw TranscriptionFailure.localeUnsupported(locale.identifier) }
        return DictationTranscriber(
            locale: supported, contentHints: [], transcriptionOptions: [.punctuation],
            reportingOptions: [], attributeOptions: [])
    }
}

/// One hold. Audio arrives on the capture thread through `append`; everything
/// it shares with `finish` and `cancel` sits behind one lock.
@available(macOS 26, *)
final class AppleDictationSession: TranscriptionSession {

    private struct State {
        var analyzer: SpeechAnalyzer?
        var input: AsyncStream<AnalyzerInput>.Continuation?
        var collector: Task<String, any Error>?
        var format: AVAudioFormat?
        var converter: AVAudioConverter?
        var appended = 0
        /// No more audio: finishing or cancelled.
        var closed = false
        var cancelled = false
    }

    private let state = Mutex(State())
    private let finishLimit: Duration

    init(finishLimit: Duration) {
        self.finishLimit = finishLimit
    }

    /// Builds and starts the analyzer. A `cancel()` that arrives meanwhile
    /// (the start timed out) wins: whatever was built is torn down.
    func open(locale: Locale) async throws {
        let transcriber = try await AppleDictationProvider.transcriber(for: locale)
        switch await AssetInventory.status(forModules: [transcriber]) {
        case .installed: break
        case .unsupported: throw TranscriptionFailure.localeUnsupported(locale.identifier)
        case .supported, .downloading: throw TranscriptionFailure.assetsInstalling
        @unknown default: throw TranscriptionFailure.recognitionFailed
        }
        guard
            let format = await SpeechAnalyzer.bestAvailableAudioFormat(
                compatibleWith: [transcriber])
        else { throw TranscriptionFailure.recognitionFailed }

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let (stream, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let collector = Task { () throws -> String in
            var parts: [String] = []
            for try await result in transcriber.results where result.isFinal {
                let text = String(result.text.characters)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { parts.append(text) }
            }
            return parts.joined(separator: " ")
        }

        let wanted = state.withLock { state in
            guard !state.cancelled else { return false }
            state.analyzer = analyzer
            state.input = input
            state.collector = collector
            state.format = format
            return true
        }
        guard wanted else {
            collector.cancel()
            await analyzer.cancelAndFinishNow()
            throw TranscriptionFailure.recognitionFailed
        }
        do {
            try await analyzer.start(inputSequence: stream)
        } catch {
            cancel()
            throw TranscriptionFailure.recognitionFailed
        }
    }

    func append(_ chunk: AudioChunk) {
        state.withLock { state in
            guard !state.closed, let input = state.input, let format = state.format,
                let buffer = Self.buffer(from: chunk, in: format, converter: &state.converter)
            else { return }
            state.appended += 1
            input.yield(AnalyzerInput(buffer: buffer))
        }
    }

    func finish() async throws -> String {
        let (analyzer, collector, appended, cancelled) = state.withLock { state in
            state.closed = true
            state.input?.finish()
            state.input = nil
            return (state.analyzer, state.collector, state.appended, state.cancelled)
        }
        guard !cancelled, let analyzer, let collector else {
            throw TranscriptionFailure.recognitionFailed
        }
        // Released before any audio got through (the hold ended while the
        // session was opening). Finalizing an analyzer that never heard
        // anything may throw, and this must stay a silent cancel, not an
        // error: the result does not depend on the analyzer at all.
        guard appended > 0 else {
            Self.tearDown(analyzer, collector)
            return ""
        }
        return try await withDeadline(
            finishLimit, onTimeout: { Self.tearDown(analyzer, collector) }
        ) {
            do {
                try await analyzer.finalizeAndFinishThroughEndOfInput()
                return try await collector.value
            } catch {
                throw TranscriptionFailure.recognitionFailed
            }
        }
    }

    func cancel() {
        let (analyzer, collector) = state.withLock { state in
            state.closed = true
            state.cancelled = true
            state.input?.finish()
            state.input = nil
            return (state.analyzer, state.collector)
        }
        if let analyzer, let collector { Self.tearDown(analyzer, collector) }
    }

    private static func tearDown(_ analyzer: SpeechAnalyzer, _ collector: Task<String, any Error>) {
        collector.cancel()
        Task { await analyzer.cancelAndFinishNow() }
    }

    /// Wraps a mono chunk in a PCM buffer and converts it to what the analyzer
    /// wants (typically a lower sample rate and 16-bit integers). The converter
    /// is kept between chunks: it carries resampling state across them.
    private static func buffer(
        from chunk: AudioChunk, in format: AVAudioFormat, converter: inout AVAudioConverter?
    ) -> AVAudioPCMBuffer? {
        guard !chunk.samples.isEmpty, chunk.sampleRate > 0,
            let sourceFormat = AVAudioFormat(
                standardFormatWithSampleRate: chunk.sampleRate, channels: 1),
            let source = AVAudioPCMBuffer(
                pcmFormat: sourceFormat, frameCapacity: AVAudioFrameCount(chunk.samples.count)),
            let channel = source.floatChannelData?[0]
        else { return nil }
        source.frameLength = source.frameCapacity
        chunk.samples.withUnsafeBufferPointer { samples in
            channel.update(from: samples.baseAddress!, count: samples.count)
        }
        if sourceFormat == format { return source }

        if converter?.inputFormat != sourceFormat {
            converter = AVAudioConverter(from: sourceFormat, to: format)
        }
        guard let converter else { return nil }
        let ratio = format.sampleRate / sourceFormat.sampleRate
        let capacity = AVAudioFrameCount((Double(source.frameLength) * ratio).rounded(.up)) + 1
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity)
        else { return nil }

        // Hand the chunk over once, then report "no data yet" rather than end
        // of stream: the converter must stay usable for the next chunk.
        let supplied = OSAllocatedUnfairLock(initialState: false)
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, inputStatus in
            let first = supplied.withLock { done in
                defer { done = true }
                return !done
            }
            inputStatus.pointee = first ? .haveData : .noDataNow
            return first ? source : nil
        }
        guard status != .error, output.frameLength > 0 else { return nil }
        return output
    }
}

/// Runs `operation` but stops waiting after `limit`: then `onTimeout` runs and
/// the caller gets `recognitionFailed`.
///
/// Unstructured on purpose. A task group waits for all its children before it
/// returns, so a Speech call that ignores cancellation would hold the caller
/// past the limit, which is the one thing this exists to prevent. The
/// operation keeps running after a timeout; `onTimeout` is what stops it.
@available(macOS 26, *)
private func withDeadline<T: Sendable>(
    _ limit: Duration,
    onTimeout: @escaping @Sendable () -> Void,
    _ operation: @escaping @Sendable () async throws -> T
) async throws -> T {
    let pending = OSAllocatedUnfairLock<CheckedContinuation<T, any Error>?>(initialState: nil)
    // Whoever takes the continuation first resumes it; the other one is late.
    let resume: @Sendable (Result<T, any Error>) -> Bool = { result in
        guard let continuation = pending.withLock({ $0.take() }) else { return false }
        continuation.resume(with: result)
        return true
    }
    return try await withCheckedThrowingContinuation { continuation in
        pending.withLock { $0 = continuation }
        let timer = Task {
            try? await Task.sleep(for: limit)
            guard !Task.isCancelled else { return }
            if resume(.failure(TranscriptionFailure.recognitionFailed)) { onTimeout() }
        }
        Task {
            let result: Result<T, any Error>
            do {
                result = .success(try await operation())
            } catch {
                result = .failure(error)
            }
            timer.cancel()
            _ = resume(result)
        }
    }
}
