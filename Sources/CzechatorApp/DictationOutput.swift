import CzechatorCore
import Foundation

/// Everything on the clipboard at one moment: per item, every type with its
/// raw bytes.
struct PasteboardSnapshot: Equatable, Sendable {
    let items: [[String: Data]]
}

@MainActor
protocol PasteboardAccess: AnyObject {
    var changeCount: Int { get }
    func snapshot() -> PasteboardSnapshot
    func restore(_ snapshot: PasteboardSnapshot)
    func setString(_ text: String)
}

@MainActor
protocol PasteKeystroke {
    func sendPaste()
}

/// Delivers dictated text: pasted at the cursor, left on the clipboard, or both.
@MainActor
struct DictationOutputWriter {
    let pasteboard: any PasteboardAccess
    let keystroke: any PasteKeystroke
    let restoreDelay: Duration

    init(
        pasteboard: any PasteboardAccess,
        keystroke: any PasteKeystroke,
        restoreDelay: Duration = .milliseconds(300)
    ) {
        self.pasteboard = pasteboard
        self.keystroke = keystroke
        self.restoreDelay = restoreDelay
    }

    func write(_ text: String, mode: DictationOutput) async {
        switch mode {
        case .clipboard:
            pasteboard.setString(text)
        case .both:
            pasteboard.setString(text)
            keystroke.sendPaste()
        case .cursor:
            let previous = pasteboard.snapshot()
            pasteboard.setString(text)
            let ours = pasteboard.changeCount
            keystroke.sendPaste()
            // The target app reads the clipboard asynchronously; restoring
            // right away would paste the old content.
            try? await Task.sleep(for: restoreDelay)
            // Someone copied in the meantime: their copy wins.
            if pasteboard.changeCount == ours {
                pasteboard.restore(previous)
            }
        }
    }
}
