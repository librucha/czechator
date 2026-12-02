import Foundation

@testable import CzechatorCore

final class FakeTranscriptionSession: TranscriptionSession, @unchecked Sendable {
    private let lock = NSLock()
    private var _chunks: [AudioChunk] = []
    private var _cancelled = false
    private var _result: Result<String, any Error>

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
        try result.get()
    }

    func cancel() {
        lock.withLock { _cancelled = true }
    }
}

final class FakeSpeechToTextProvider: SpeechToTextProvider, @unchecked Sendable {
    private let lock = NSLock()
    private var _prepareError: (any Error)?
    private var _startError: (any Error)?
    private var _startDelay: Duration = .zero
    private var _startCount = 0
    private var _prepareCount = 0
    private let session: FakeTranscriptionSession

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
    var startDelay: Duration {
        get { lock.withLock { _startDelay } }
        set { lock.withLock { _startDelay = newValue } }
    }
    var startCount: Int { lock.withLock { _startCount } }
    var prepareCount: Int { lock.withLock { _prepareCount } }

    func prepare(locale: Locale) async throws {
        lock.withLock { _prepareCount += 1 }
        if let error = prepareError { throw error }
    }

    func start(locale: Locale) async throws -> any TranscriptionSession {
        lock.withLock { _startCount += 1 }
        let delay = startDelay
        if delay > .zero { try await Task.sleep(for: delay) }
        if let error = startError { throw error }
        return session
    }
}
