import Foundation

public enum DictationOutcome: Sendable, Equatable {
    case text(String)
    case cancelled
    case failed(TranscriptionFailure)
}

/// Turns a finished recording into an outcome: cleaned text, a silent cancel
/// (nothing but silence or fillers), or a categorised failure.
public struct DictationFinisher: Sendable {
    private let cleaner: FillerCleaner

    public init(cleaner: FillerCleaner) {
        self.cleaner = cleaner
    }

    public func finish(_ session: any TranscriptionSession) async -> DictationOutcome {
        do {
            let raw = try await session.finish()
            let cleaned = cleaner.clean(raw)
            if cleaned.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return .cancelled
            }
            return .text(cleaned)
        } catch let failure as TranscriptionFailure {
            return .failed(failure)
        } catch {
            return .failed(.recognitionFailed)
        }
    }
}
