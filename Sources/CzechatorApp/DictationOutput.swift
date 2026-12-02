import CzechatorCore
import Foundation

/// Everything on the clipboard at one moment: per item, every type with its
/// raw bytes.
struct PasteboardSnapshot: Equatable, Sendable {
    let items: [[String: Data]]
}

/// The nspasteboard.org conventions clipboard-history tools (Maccy, Paste,
/// Alfred, Raycast, ...) honour: an item carrying these types is not recorded.
/// The data is irrelevant; the presence of the type is the signal.
enum PasteboardMarker {
    /// "Gone again shortly" — the paste-then-restore of cursor mode.
    static let transient = "org.nspasteboard.TransientType"
    /// "Do not show or keep" — the dictated text may be private.
    static let concealed = "org.nspasteboard.ConcealedType"

    static let transientWrite = [transient, concealed]
}

@MainActor
protocol PasteboardAccess: AnyObject {
    var changeCount: Int { get }
    func snapshot() -> PasteboardSnapshot
    func restore(_ snapshot: PasteboardSnapshot)
    /// `transient` adds the `PasteboardMarker` types, so clipboard-history
    /// tools skip the write.
    func setString(_ text: String, transient: Bool)
}

extension PasteboardAccess {
    func setString(_ text: String) { setString(text, transient: false) }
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
            // Only here: the text is gone again in a moment, so history tools
            // should not keep it. `both` and `clipboard` leave it for the user,
            // who may want it in their history like any copy.
            pasteboard.setString(text, transient: true)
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
