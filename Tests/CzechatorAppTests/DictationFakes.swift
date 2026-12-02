import CzechatorCore
import Foundation

@testable import CzechatorApp

// MARK: - Output

@MainActor
final class FakePasteboard: PasteboardAccess {
    private(set) var changeCount = 0
    private(set) var items: [[String: Data]]

    var contents: String? {
        items.first?["public.utf8-plain-text"].flatMap { String(data: $0, encoding: .utf8) }
    }

    init(initial: String? = nil) {
        items = initial.map { [["public.utf8-plain-text": Data($0.utf8)]] } ?? []
    }

    func snapshot() -> PasteboardSnapshot { PasteboardSnapshot(items: items) }

    func restore(_ snapshot: PasteboardSnapshot) {
        items = snapshot.items
        changeCount += 1
    }

    /// Transient writes carry the nspasteboard.org markers, as empty data,
    /// next to the text — the way `LivePasteboard` writes them.
    func setString(_ text: String, transient: Bool) {
        var item = ["public.utf8-plain-text": Data(text.utf8)]
        if transient {
            for marker in PasteboardMarker.transientWrite { item[marker] = Data() }
        }
        items = [item]
        changeCount += 1
    }

    /// The types on the first item, apart from the text itself.
    var markers: Set<String> {
        Set(items.first?.keys.filter { $0 != "public.utf8-plain-text" } ?? [])
    }
}

@MainActor
final class SpyKeystroke: PasteKeystroke {
    private(set) var pastes = 0
    /// Runs inside the keystroke; lets a test simulate what happens while the
    /// target app is pasting.
    var onPaste: () -> Void = {}

    func sendPaste() {
        pastes += 1
        onPaste()
    }
}

// MARK: - Speech

/// A latch an async call can be parked on until the test opens it.
/// No lock is held across an await.
final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var open = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(open: Bool = true) {
        self.open = open
    }

    func close() {
        lock.withLock { open = false }
    }

    func wait() async {
        await withCheckedContinuation { continuation in
            let resumeNow = lock.withLock { () -> Bool in
                if open { return true }
                waiters.append(continuation)
                return false
            }
            if resumeNow { continuation.resume() }
        }
    }

    func release() {
        let parked = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
            open = true
            defer { waiters = [] }
            return waiters
        }
        parked.forEach { $0.resume() }
    }
}

final class FakeTranscriptionSession: TranscriptionSession, @unchecked Sendable {
    private let lock = NSLock()
    private var _chunks: [AudioChunk] = []
    private var _cancelled = false
    private var _result: Result<String, any Error>
    /// `finish()` waits for it; closed, it holds the controller in `.finishing`.
    let finishGate = Gate()

    init(result: Result<String, any Error> = .success("")) {
        _result = result
    }

    var chunks: [AudioChunk] { lock.withLock { _chunks } }
    var cancelled: Bool { lock.withLock { _cancelled } }
    var result: Result<String, any Error> {
        get { lock.withLock { _result } }
        set { lock.withLock { _result = newValue } }
    }

    func append(_ chunk: AudioChunk) {
        lock.withLock { _chunks.append(chunk) }
    }

    func finish() async throws -> String {
        await finishGate.wait()
        return try result.get()
    }

    func cancel() {
        lock.withLock { _cancelled = true }
    }
}

final class FakeSpeechToTextProvider: SpeechToTextProvider, @unchecked Sendable {
    private let lock = NSLock()
    private var _prepareError: (any Error)?
    private var _startError: (any Error)?
    private var _startCount = 0
    private var _prepareCount = 0
    private var _lastLocale: Locale?
    private let session: FakeTranscriptionSession
    /// `start` waits for it; closed, it simulates a slow session start
    /// (language assets loading) without a real sleep.
    let startGate = Gate()

    init(session: FakeTranscriptionSession = FakeTranscriptionSession()) {
        self.session = session
    }

    var prepareError: (any Error)? {
        get { lock.withLock { _prepareError } }
        set { lock.withLock { _prepareError = newValue } }
    }
    var startError: (any Error)? {
        get { lock.withLock { _startError } }
        set { lock.withLock { _startError = newValue } }
    }
    var startCount: Int { lock.withLock { _startCount } }
    var prepareCount: Int { lock.withLock { _prepareCount } }
    var lastLocale: Locale? { lock.withLock { _lastLocale } }

    func prepare(locale: Locale) async throws {
        lock.withLock {
            _prepareCount += 1
            _lastLocale = locale
        }
        if let error = prepareError { throw error }
    }

    func start(locale: Locale) async throws -> any TranscriptionSession {
        lock.withLock {
            _startCount += 1
            _lastLocale = locale
        }
        await startGate.wait()
        if let error = startError { throw error }
        return session
    }
}

// MARK: - Capture and sounds

/// Shared, ordered record of side effects, so a test can check that one
/// happened before another.
@MainActor
final class EventLog {
    private(set) var events: [String] = []
    func record(_ event: String) { events.append(event) }
}

@MainActor
final class FakeCapture: AudioCapture {
    var startError: (any Error)?
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private(set) var isRunning = false
    private var onChunk: (@Sendable (AudioChunk) -> Void)?
    private let log: EventLog

    init(log: EventLog) {
        self.log = log
    }

    func start(_ onChunk: @escaping @Sendable (AudioChunk) -> Void) throws {
        startCount += 1
        log.record("capture.start")
        if let startError { throw startError }
        self.onChunk = onChunk
        isRunning = true
    }

    func stop() {
        stopCount += 1
        if isRunning { log.record("capture.stop") }
        isRunning = false
        onChunk = nil
    }

    /// Delivers a chunk the way the real tap does: off the main thread.
    func emit(_ chunk: AudioChunk) async {
        guard let onChunk else { return }
        await Task.detached { onChunk(chunk) }.value
    }
}

@MainActor
final class SpySounds: DictationSounds {
    private(set) var starts = 0
    private(set) var ends = 0
    private let log: EventLog

    init(log: EventLog) {
        self.log = log
    }

    func playStart() {
        starts += 1
        log.record("playStart")
    }

    func playEnd() {
        ends += 1
        log.record("playEnd")
    }
}
