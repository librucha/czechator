import CzechatorCore
import Foundation
import Testing

@testable import CzechatorApp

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

    func setString(_ text: String) {
        items = [["public.utf8-plain-text": Data(text.utf8)]]
        changeCount += 1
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

@MainActor
private func makeWriter(_ board: FakePasteboard, _ spy: SpyKeystroke) -> DictationOutputWriter {
    DictationOutputWriter(pasteboard: board, keystroke: spy, restoreDelay: .zero)
}

@MainActor
@Test func clipboardModeOnlySetsText() async {
    let board = FakePasteboard(initial: "stare")
    let spy = SpyKeystroke()
    await makeWriter(board, spy).write("ahoj", mode: .clipboard)
    #expect(board.contents == "ahoj")
    #expect(spy.pastes == 0)
}

@MainActor
@Test func bothModePastesAndKeepsText() async {
    let board = FakePasteboard(initial: "stare")
    let spy = SpyKeystroke()
    await makeWriter(board, spy).write("ahoj", mode: .both)
    #expect(board.contents == "ahoj")
    #expect(spy.pastes == 1)
}

@MainActor
@Test func cursorModePastesThenRestores() async {
    let board = FakePasteboard(initial: "stare")
    let spy = SpyKeystroke()
    var seenDuringPaste: String?
    spy.onPaste = { seenDuringPaste = board.contents }
    await makeWriter(board, spy).write("ahoj", mode: .cursor)
    #expect(seenDuringPaste == "ahoj")
    #expect(board.contents == "stare")
    #expect(spy.pastes == 1)
}

@MainActor
@Test func cursorDoesNotRestoreOverANewerCopy() async {
    let board = FakePasteboard(initial: "stare")
    let spy = SpyKeystroke()
    spy.onPaste = { board.setString("uzivatelova kopie") }
    await makeWriter(board, spy).write("ahoj", mode: .cursor)
    #expect(board.contents == "uzivatelova kopie")
}
