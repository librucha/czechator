import Foundation
import Testing
import Yams

@testable import CzechatorCore

private func temporaryStore() -> (ConfigStore, URL) {
    let directory = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("czechator-test-\(UUID().uuidString)")
    let url = directory.appendingPathComponent("config.yaml")
    return (ConfigStore(url: url), url)
}

private func write(_ yaml: String, to url: URL) throws {
    try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try yaml.write(to: url, atomically: true, encoding: .utf8)
}

private let profilesYAML = """
    activeProfile: local
    profiles:
      local:
        kind: ollama
        endpoint: http://localhost:11434
        model: gemma3:4b
        temperature: 0
        timeoutSeconds: 30
    """

private func decode(dictation: String) throws -> Config {
    let indented = dictation.split(separator: "\n").map { "  " + $0 }.joined(separator: "\n")
    return try YAMLDecoder().decode(
        Config.self, from: profilesYAML + "\ndictation:\n" + indented + "\n")
}

@Test func missingSectionUsesDefaults() throws {
    let config = try YAMLDecoder().decode(Config.self, from: profilesYAML)
    #expect(config.dictation == .builtIn)
    #expect(config.dictationIssue == nil)
}

@Test func defaultsMatchTheSpec() {
    let d = DictationConfig.builtIn
    #expect(d.enabled == false)
    #expect(d.modifier == .rightCommand)
    #expect(d.holdMs == 300)
    #expect(d.output == .both)
    #expect(d.locale == "cs-CZ")
    #expect(d.transcriber.kind == .apple)
    #expect(d.fillers == ["ehm", "eh", "hm", "hmm", "eee"])
    #expect(d.sound == true)
    #expect(TranscriberKind.apple.label == "Apple (na zařízení)")
}

@Test func roundTripKeepsEveryKey() throws {
    let (store, _) = temporaryStore()
    var config = try store.load()
    config.dictation = DictationConfig(
        enabled: true, modifier: .rightOption, holdMs: 450, output: .clipboard,
        locale: "en-US", transcriber: TranscriberConfig(kind: .apple),
        fillers: ["um", "uh"], sound: false)
    try store.save(config)
    #expect(try store.load() == config)
}

@Test func holdMsIsClamped() throws {
    #expect(try decode(dictation: "holdMs: 5").dictation.holdMs == 100)
    #expect(try decode(dictation: "holdMs: 99999").dictation.holdMs == 2000)
    var d = DictationConfig.builtIn
    d.holdMs = 1
    #expect(d.holdMs == 100)
}

@Test func unknownTranscriberDisablesOnlyDictation() throws {
    let config = try decode(dictation: "transcriber:\n  kind: openai-compat")
    #expect(config.dictation == .builtIn)
    #expect(config.dictation.enabled == false)
    #expect(config.dictationIssue == .unknownTranscriber("openai-compat"))
    #expect(config.activeProfile == "local")
    #expect(config.profiles["local"]?.model == "gemma3:4b")
    try config.validate()
}

@Test func misspelledModifierIsMalformedWithPath() throws {
    let config = try decode(dictation: "modifier: rightComand")
    #expect(config.dictationIssue == .malformed(path: "dictation.modifier"))
}

@Test func emptyFillerIsRejected() throws {
    let config = try decode(dictation: "fillers: [ehm, \" \"]")
    #expect(config.dictationIssue == .emptyFiller)
}

@Test func emptyLocaleIsRejected() throws {
    #expect(try decode(dictation: "locale: \"  \"").dictationIssue == .emptyLocale)
}

@Test func fillersAreStoredTrimmed() throws {
    #expect(try decode(dictation: "fillers: [\" ehm \"]").dictation.fillers == ["ehm"])
}

@Test func storeLoadSurvivesBrokenDictation() throws {
    let (store, url) = temporaryStore()
    try write(profilesYAML + "\ndictation:\n  modifier: nonsense\n", to: url)
    let config = try store.load()
    #expect(config.dictationIssue != nil)
}

@Test func savingWithBrokenDictationKeepsTheSectionOnDisk() throws {
    let (store, url) = temporaryStore()
    try write(profilesYAML + "\ndictation:\n  transcriber:\n    kind: whisper\n", to: url)
    var config = try store.load()
    config.features.historySize = 7
    try store.save(config)
    let text = try String(contentsOf: url, encoding: .utf8)
    #expect(text.contains("kind: whisper"))
    #expect(try store.load().dictationIssue == .unknownTranscriber("whisper"))
}

@Test func clearingTheIssueWritesTheSection() throws {
    let (store, url) = temporaryStore()
    try write(profilesYAML + "\ndictation:\n  transcriber:\n    kind: whisper\n", to: url)
    var config = try store.load()
    config.dictation = .builtIn
    config.dictationIssue = nil
    try store.save(config)
    let text = try String(contentsOf: url, encoding: .utf8)
    #expect(text.contains("kind: apple"))
    #expect(!text.contains("whisper"))
}

@Test func dictationIssueMessagesAreCzech() {
    let unknown = ErrorMessages.describe(DictationConfigError.unknownTranscriber("x"))
    #expect(unknown.contains("x") && unknown.contains("apple"))
    let malformed = ErrorMessages.describe(
        DictationConfigError.malformed(path: "dictation.modifier"))
    #expect(malformed.contains("dictation.modifier"))
    #expect(!ErrorMessages.describe(DictationConfigError.emptyLocale).isEmpty)
    #expect(!ErrorMessages.describe(DictationConfigError.emptyFiller).isEmpty)
}
