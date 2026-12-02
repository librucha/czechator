import CzechatorCore
import Foundation
import Testing

@testable import CzechatorApp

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
@Test func cursorModeMarksItsTemporaryCopyForClipboardHistoryTools() async {
    let board = FakePasteboard(initial: "stare")
    let spy = SpyKeystroke()
    var markersDuringPaste: Set<String> = []
    spy.onPaste = { markersDuringPaste = board.markers }
    await makeWriter(board, spy).write("ahoj", mode: .cursor)
    #expect(
        markersDuringPaste == ["org.nspasteboard.TransientType", "org.nspasteboard.ConcealedType"])
    #expect(board.markers.isEmpty)  // the restored copy is the user's, unmarked
}

@MainActor
@Test func textTheUserKeepsIsNotMarked() async {
    for mode in [DictationOutput.clipboard, .both] {
        let board = FakePasteboard(initial: "stare")
        await makeWriter(board, SpyKeystroke()).write("ahoj", mode: mode)
        #expect(board.contents == "ahoj")
        #expect(board.markers.isEmpty)
    }
}

@MainActor
@Test func cursorDoesNotRestoreOverANewerCopy() async {
    let board = FakePasteboard(initial: "stare")
    let spy = SpyKeystroke()
    spy.onPaste = { board.setString("uzivatelova kopie") }
    await makeWriter(board, spy).write("ahoj", mode: .cursor)
    #expect(board.contents == "uzivatelova kopie")
}
