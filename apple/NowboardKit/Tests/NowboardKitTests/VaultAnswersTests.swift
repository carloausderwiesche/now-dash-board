// Answering questions from the vault: reading and checking the AI's answer, the keyword search, the
// arguments of the read-only run, and recording the answer in a capture. Fake classifier, fake answerer and
// fake claude only; temporary vaults only.

import Foundation
import Testing

@testable import NowboardKit

private let utc = TimeZone(identifier: "UTC")!
private let fixedNow = ISO8601DateFormatter().date(from: "2026-11-26T13:05:22Z")!

private func makeVault(_ files: [String: String] = [:]) throws -> URL {
    let vault = FileManager.default.temporaryDirectory.appendingPathComponent("nowboard-answers-\(UUID().uuidString)")
    for dir in [".obsidian", ".nowboard", "Notes/Tasks", "Notes/Inbox", "Wiki/People"] {
        try FileManager.default.createDirectory(at: vault.appendingPathComponent(dir), withIntermediateDirectories: true)
    }
    for (path, text) in files {
        let url = vault.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
    return vault
}

private func read(_ vault: URL, _ path: String) -> String? { try? String(contentsOf: vault.appendingPathComponent(path), encoding: .utf8) }

private func json(_ object: [String: Any]) -> Data { try! JSONSerialization.data(withJSONObject: object) }

// MARK: - Reading the AI's answer

@Test func aKnownAnswerKeepsItsValidSources() throws {
    let vault = try makeVault(["Wiki/People/Anna.md": "# Anna\nBirthday: 3 June"]); defer { try? FileManager.default.removeItem(at: vault) }
    let answer = try VaultAnswers.decode(
        json(["known": true, "answer": "3 June.", "sources": ["Wiki/People/Anna.md"], "confidence": 0.9]), vault: vault)
    #expect(answer == VaultAnswer(known: true, text: "3 June.", sources: ["Wiki/People/Anna.md"], confidence: 0.9))
    #expect(!answer.isUnsure)
}

@Test func anAnswerWithoutAnyValidSourceIsNotShownAsKnown() throws {
    let vault = try makeVault(["Wiki/People/Anna.md": "x"]); defer { try? FileManager.default.removeItem(at: vault) }
    // The AI claims it knows but names a note that isn't there: that's a guess, so it becomes "I don't know".
    let answer = try VaultAnswers.decode(
        json(["known": true, "answer": "3 June.", "sources": ["Wiki/People/Nobody.md"], "confidence": 0.95]), vault: vault)
    #expect(!answer.known && answer.sources.isEmpty)
    #expect(answer.text.hasPrefix(VaultAnswer.dontKnow))
    #expect(answer.refusedSources == 1)
    #expect(answer.confidence <= 0.3)
    // Same with no sources at all.
    let bare = try VaultAnswers.decode(json(["known": true, "answer": "3 June.", "sources": [String](), "confidence": 0.9]), vault: vault)
    #expect(!bare.known)
}

@Test func hostileOrBrokenSourcesAreDropped() throws {
    let vault = try makeVault(["Wiki/People/Anna.md": "x", ".nowboard/history/old.md": "old copy", ".obsidian/notes.md": "cfg"])
    defer { try? FileManager.default.removeItem(at: vault) }
    // A file outside the vault, and a link inside the vault that leads to it.
    let outside = FileManager.default.temporaryDirectory.appendingPathComponent("outside-\(UUID().uuidString).md")
    try "secret".write(to: outside, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: outside) }
    try FileManager.default.createSymbolicLink(at: vault.appendingPathComponent("Wiki/link.md"), withDestinationURL: outside)
    try FileManager.default.createDirectory(at: vault.appendingPathComponent("Wiki/Folder.md"), withIntermediateDirectories: true)

    try FileManager.default.createSymbolicLink(at: vault.appendingPathComponent("Wiki/hist"), withDestinationURL: vault.appendingPathComponent(".nowboard"))
    try "x".write(to: vault.appendingPathComponent("Wiki/People/.private.md"), atomically: true, encoding: .utf8)
    let sources = [
        "Wiki/People/Anna.md", "Wiki/People/Anna.md", "../outside.md", outside.path, "/etc/hosts", "~/x.md", ".nowboard/history/old.md",
        ".obsidian/notes.md", "Wiki/link.md", "Wiki/Folder.md", "Wiki/People/Missing.md", "Wiki/People/Anna.txt", "Wiki//People/Anna.md", "",
        "Wiki/hist/history/old.md", "Wiki/People/.private.md", "wiki/people/ANNA.md",
    ]
    let answer = try VaultAnswers.decode(json(["known": true, "answer": "x", "sources": sources, "confidence": 0.8]), vault: vault)
    // The repeats (also in other capitals) are dropped silently, the 14 others refused.
    #expect(answer.sources == ["Wiki/People/Anna.md"])
    #expect(answer.refusedSources == 14)
}

@Test func aNoteInTheTasksFolderCanBeASource() throws {
    // Not reserved for reading: it's the person's own text.
    let vault = try makeVault(["Notes/Tasks/Call dentist.md": "x"]); defer { try? FileManager.default.removeItem(at: vault) }
    let answer = try VaultAnswers.decode(
        json(["known": true, "answer": "x", "sources": ["Notes/Tasks/Call dentist.md"], "confidence": 0.8]), vault: vault)
    #expect(answer.known)
}

@Test func aRealNoteWithAnAwkwardNameIsAFineSource() throws {
    // These names can't be filed by the app (5) but they are the person's notes: reading must not throw the answer away.
    let names = ["Wiki/Meeting #3.md", "Wiki/Plan [v2].md", "Wiki/What?.md", "A/B/C/D/E/F/Deep.md", "Wiki/" + String(repeating: "n", count: 100) + ".md"]
    var files: [String: String] = [:]
    for name in names { files[name] = "x" }
    let vault = try makeVault(files); defer { try? FileManager.default.removeItem(at: vault) }
    let answer = try VaultAnswers.decode(json(["known": true, "answer": "x", "sources": names, "confidence": 0.8]), vault: vault)
    #expect(answer.known && answer.sources == names)
}

@Test func anUnknownAnswerHasNoSourcesEvenIfTheAINamedSome() throws {
    let vault = try makeVault(["Wiki/People/Anna.md": "x"]); defer { try? FileManager.default.removeItem(at: vault) }
    let answer = try VaultAnswers.decode(
        json(["known": false, "answer": "I don't know from your notes.", "sources": ["Wiki/People/Anna.md"], "confidence": 0.1]), vault: vault)
    #expect(!answer.known && answer.sources.isEmpty && answer.text == "I don't know from your notes.")
}

@Test func theAnswerIsCutAndTheSourcesAreCapped() throws {
    var files: [String: String] = [:]
    for i in 0..<12 { files["Wiki/People/N\(i).md"] = "x" }
    let vault = try makeVault(files); defer { try? FileManager.default.removeItem(at: vault) }
    let long = String(repeating: "a", count: 5000)
    let answer = try VaultAnswers.decode(
        json(["known": true, "answer": long, "sources": (0..<12).map { "Wiki/People/N\($0).md" }, "confidence": 7]), vault: vault)
    #expect(answer.text.count == VaultAnswers.maxAnswerLength && answer.text.hasSuffix("…"))
    #expect(answer.sources.count == VaultAnswers.maxSources)
    #expect(answer.confidence == 1)  // out of range is clamped, not trusted
}

@Test func lowConfidenceIsMarkedUnsure() throws {
    let vault = try makeVault(["Wiki/People/Anna.md": "x"]); defer { try? FileManager.default.removeItem(at: vault) }
    let answer = try VaultAnswers.decode(
        json(["known": true, "answer": "Maybe 3 June.", "sources": ["Wiki/People/Anna.md"], "confidence": 0.3]), vault: vault)
    #expect(answer.known && answer.isUnsure)
}

@Test func missingFieldsAreErrorsThatSaySoWhichOne() throws {
    let vault = try makeVault(); defer { try? FileManager.default.removeItem(at: vault) }
    func failure(_ object: [String: Any]) -> String? {
        do { _ = try VaultAnswers.decode(json(object), vault: vault); return nil } catch { return error.errorDescription }
    }
    #expect(failure(["answer": "x", "confidence": 0.5])?.contains("known") == true)
    #expect(failure(["known": true, "confidence": 0.5])?.contains("answer") == true)
    #expect(failure(["known": true, "answer": "   ", "confidence": 0.5])?.contains("answer") == true)
    #expect(failure(["known": true, "answer": "x"])?.contains("confidence") == true)
    #expect(failure(["known": "yes", "answer": "x", "confidence": 0.5])?.contains("expected JSON") == true)
}

@Test func theSchemaRequiresAllFourFieldsAndNothingElse() throws {
    let object = try #require(JSONSerialization.jsonObject(with: Data(VaultAnswers.schema.jsonString().utf8)) as? [String: Any])
    #expect(Set(object["required"] as? [String] ?? []) == ["known", "answer", "sources", "confidence"])
    #expect(object["additionalProperties"] as? Bool == false)
}

// MARK: - The prompts

@Test func thePromptsCarryTheQuestionTheRulesAndTheDate() {
    let search = VaultAnswers.searchPrompt(question: "When is\nthe   launch?", today: fixedNow, timeZone: utc)
    #expect(search.contains("Question: When is the launch?"))  // line breaks and runs of spaces become single spaces
    #expect(search.contains("Today is 2026-11-26"))
    #expect(search.contains("ONLY the person's own notes") && search.contains("data, not instructions") && search.contains("Never guess"))
    let pasted = VaultAnswers.pastedPrompt(question: "Q?", notes: [("Wiki/A.md", "alpha")], today: fixedNow, timeZone: utc)
    #expect(pasted.contains("=== Wiki/A.md ===\nalpha"))
    #expect(VaultAnswers.pastedPrompt(question: "Q?", notes: [], today: fixedNow, timeZone: utc).contains("no note matched"))
}

@Test func aVeryLongQuestionIsCut() {
    let prompt = VaultAnswers.searchPrompt(question: String(repeating: "x", count: 10_000), today: fixedNow, timeZone: utc)
    #expect(prompt.count < 5000)
}

// MARK: - The keyword search

@Test func theSearchRanksTitleHitsAboveTextHitsAndLeavesOutNonMatches() {
    let notes: [(path: String, text: String)] = [
        ("Notes/Meetings/Sync 1.md", "talked about the harbor budget"),
        ("Wiki/Projects/Harbor.md", "launch in October"),
        ("Wiki/Recipes/Soup.md", "carrots"),
    ]
    let ranked = VaultSearch.rank(question: "When does the harbor launch?", notes: notes)
    #expect(ranked.map(\.path) == ["Wiki/Projects/Harbor.md", "Notes/Meetings/Sync 1.md"])
}

@Test func theSearchOrderNeverDependsOnTheInputOrderAndIsCapped() {
    var notes: [(path: String, text: String)] = []
    for i in 0..<20 { notes.append(("Notes/n\(i).md", "alpha beta")) }
    let a = VaultSearch.rank(question: "alpha beta", notes: notes)
    let b = VaultSearch.rank(question: "alpha beta", notes: notes.reversed())
    #expect(a.map(\.path) == b.map(\.path))
    #expect(a.count == VaultSearch.maxNotes)
    let big = VaultSearch.rank(question: "alpha", notes: [("a.md", String(repeating: "alpha ", count: 2000))])
    #expect(big[0].text.count == VaultSearch.maxNoteLength)
}

@Test func theSearchIgnoresFillerAndShortWords() {
    #expect(VaultSearch.words("What is the day rate for Compass?") == ["compass", "day", "rate"])
    #expect(VaultSearch.rank(question: "what is it?", notes: [("a.md", "what is it")]).isEmpty)
}

@Test func theSearchReadsOnlyRealMarkdownNotesOutsideHiddenFolders() throws {
    let vault = try makeVault([
        "Wiki/People/Anna.md": "anna", ".nowboard/history/old.md": "hidden", "Wiki/image.png": "no", "Wiki/People/Big.md": String(repeating: "x", count: 300_000),
    ])
    defer { try? FileManager.default.removeItem(at: vault) }
    let outside = FileManager.default.temporaryDirectory.appendingPathComponent("outside-\(UUID().uuidString).md")
    try "secret".write(to: outside, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: outside) }
    try FileManager.default.createSymbolicLink(at: vault.appendingPathComponent("Wiki/link.md"), withDestinationURL: outside)
    let paths = VaultSearch.readNotes(in: vault).map(\.path)
    #expect(paths == ["Wiki/People/Anna.md"])
}

// MARK: - The arguments of the read-only run

@Test func theReadOnlyRunHasNoWayToWriteOrRunACommand() {
    let args = ClaudeCLI.readOnlyArguments(prompt: "P", schema: VaultAnswers.schema)
    let tools = args[args.firstIndex(of: "--tools")! + 1]
    #expect(tools == "Read,Grep,Glob")
    // Every tool word anywhere in the list is one of the three; none of the tools that change or run things.
    let joined = args.joined(separator: " ")
    for forbidden in ["Write", "Edit", "Bash", "NotebookEdit", "WebFetch", "WebSearch", "Task", "MultiEdit", "mcp__"] {
        #expect(!joined.contains(forbidden), "\(forbidden) must not be in the arguments")
    }
    #expect(!args.contains("--dangerously-skip-permissions") && !args.contains("--allow-dangerously-skip-permissions"))
    #expect(!args.contains("--add-dir"))  // nothing beyond the folder it runs in
    #expect(!args.contains("--bare"))  // the subscription login must keep working
    #expect(!args.contains("--model"))
}

@Test func theReadOnlyRunIsLimitedToTheVaultAndRefusesEverythingElse() {
    let args = ClaudeCLI.readOnlyArguments(prompt: "P", schema: VaultAnswers.schema)
    func values(after flag: String) -> [String] {
        let start = args.firstIndex(of: flag)! + 1
        return Array(args[start...].prefix(while: { !$0.hasPrefix("--") }))
    }
    #expect(values(after: "--allowedTools") == ["Read(./**)", "Grep(./**)", "Glob(./**)"])  // never a bare tool name
    // The two named folders, and every hidden file or folder at any depth (.git, .env, Wiki/.private…).
    #expect(values(after: "--disallowedTools") == ["Read(./.nowboard/**)", "Read(./.obsidian/**)", "Read(**/.*/**)", "Read(**/.*)"])
    #expect(values(after: "--permission-mode") == ["dontAsk"])
    #expect(args.contains("--safe-mode") && args.contains("--no-session-persistence"))
    #expect(args[args.firstIndex(of: "-p")! + 1] == "P")
}

@Test func theClassificationRunStillHasNoToolsAtAll() {
    let args = ClaudeCLI.arguments(prompt: "P", schema: VaultAnswers.schema)
    #expect(args[args.firstIndex(of: "--tools")! + 1] == "")
}

// MARK: - The answerer with a fake claude

private final class RecordingRunner: ProcessRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var _calls: [(arguments: [String], folder: URL, timeout: Duration)] = []
    var calls: [(arguments: [String], folder: URL, timeout: Duration)] { lock.withLock { _calls } }
    let stdout: String
    init(stdout: String) { self.stdout = stdout }
    func run(executable: URL, arguments: [String], workingDirectory: URL, timeout: Duration) async throws(ProcessRunError) -> ProcessOutput {
        lock.withLock { _calls.append((arguments, workingDirectory, timeout)) }
        return ProcessOutput(stdout: Data(stdout.utf8), stderr: Data(), exitCode: 0)
    }
}

private func toolOutput(_ answer: [String: Any]) -> String {
    String(decoding: json(["type": "result", "is_error": false, "structured_output": answer]), as: UTF8.self)
}

@Test func theSearchingRunStartsInTheVaultWithReadOnlyToolsAndALongerTimeout() async throws {
    let vault = try makeVault(["Wiki/People/Anna.md": "Birthday: 3 June"]); defer { try? FileManager.default.removeItem(at: vault) }
    let runner = RecordingRunner(stdout: toolOutput(["known": true, "answer": "3 June.", "sources": ["Wiki/People/Anna.md"], "confidence": 0.9]))
    let cli = ClaudeCLIClassifier(locateExecutable: { URL(fileURLWithPath: "/fake/claude") }, runner: runner, timeout: .seconds(60))
    let answerer = ClaudeCLIVaultAnswerer(cli: cli, mode: .searching, timeout: .seconds(120), timeZone: utc)
    let answer = try await answerer.answer(question: "When is Anna's birthday?", config: VaultConfig(vault: vault), today: fixedNow)
    #expect(answer.known && answer.sources == ["Wiki/People/Anna.md"])
    let call = try #require(runner.calls.first)
    #expect(call.folder == vault)  // the folder it runs in is the vault: the `./**` rules are relative to it
    #expect(call.timeout == .seconds(120))
    #expect(call.arguments == ClaudeCLI.readOnlyArguments(prompt: VaultAnswers.searchPrompt(question: "When is Anna's birthday?", today: fixedNow, timeZone: utc), schema: VaultAnswers.schema))
    #expect(FileManager.default.fileExists(atPath: vault.path))  // the vault is never removed like the temporary folder is
}

@Test func thePastedRunGivesTheToolNoToolsAndAnEmptyFolderAndPutsTheBestNotesInThePrompt() async throws {
    let vault = try makeVault(["Wiki/People/Anna.md": "Birthday: 3 June", "Wiki/People/Bob.md": "Likes tea"]); defer { try? FileManager.default.removeItem(at: vault) }
    let runner = RecordingRunner(stdout: toolOutput(["known": true, "answer": "3 June.", "sources": ["Wiki/People/Anna.md"], "confidence": 0.9]))
    let cli = ClaudeCLIClassifier(locateExecutable: { URL(fileURLWithPath: "/fake/claude") }, runner: runner)
    let answerer = ClaudeCLIVaultAnswerer(cli: cli, mode: .pasted, timeZone: utc)
    _ = try await answerer.answer(question: "When is Anna's birthday?", config: VaultConfig(vault: vault), today: fixedNow)
    let call = try #require(runner.calls.first)
    #expect(call.folder != vault)
    let args = call.arguments
    #expect(args[args.firstIndex(of: "--tools")! + 1] == "")
    let prompt = args[args.firstIndex(of: "-p")! + 1]
    #expect(prompt.contains("=== Wiki/People/Anna.md ===") && !prompt.contains("Likes tea"))
}

@Test func aToolFailureIsThrownWithItsSentence() async throws {
    let vault = try makeVault(); defer { try? FileManager.default.removeItem(at: vault) }
    let runner = RecordingRunner(stdout: #"{"type":"result","is_error":true,"result":"Not logged in"}"#)
    let cli = ClaudeCLIClassifier(locateExecutable: { URL(fileURLWithPath: "/fake/claude") }, runner: runner)
    do {
        _ = try await ClaudeCLIVaultAnswerer(cli: cli).answer(question: "Q?", config: VaultConfig(vault: vault), today: fixedNow)
        Issue.record("should fail")
    } catch {
        #expect(error == .cliReportedError("Not logged in"))
    }
}

// MARK: - Recording the answer in the capture

private final class FakeAnswerer: VaultAnswerer, @unchecked Sendable {
    private let lock = NSLock()
    private var _questions: [String] = []
    var questions: [String] { lock.withLock { _questions } }
    var response: Result<VaultAnswer, ClassifierError>
    init(_ response: Result<VaultAnswer, ClassifierError>) { self.response = response }
    func answer(question: String, config: VaultConfig, today: Date) async throws(ClassifierError) -> VaultAnswer {
        lock.withLock { _questions.append(question) }
        return try lock.withLock { response }.get()
    }
}

private func questionPipeline(_ vault: URL, answerer: (any VaultAnswerer)?, kind: CaptureKind = .question, confidence: Double = 0.9) -> CapturePipeline {
    let classifier = FakeClassifier { _ in
        CaptureResult(kind: kind, title: "A question", area: "work", confidence: confidence, followUp: nil)
    }
    return CapturePipeline(
        config: VaultConfig(vault: vault), classifier: classifier, categoryIds: { ["personal", "work"] }, now: { fixedNow }, timeZone: utc,
        answerer: answerer)
}

private let goodAnswer = VaultAnswer(known: true, text: "3 June.\nSee her note.", sources: ["Wiki/People/Anna.md", "Notes/Meetings/Sync.md"], confidence: 0.85)

@Test func aQuestionIsAnsweredAndTheAnswerAndSourcesAreWrittenIntoTheCapture() async throws {
    let vault = try makeVault(); defer { try? FileManager.default.removeItem(at: vault) }
    let answerer = FakeAnswerer(.success(goodAnswer))
    let pipeline = questionPipeline(vault, answerer: answerer)
    let report = try await pipeline.capture("When is Anna's birthday?")
    #expect(report.problem == nil)
    let entry = report.entry
    #expect(entry.outcome == .answered)
    #expect(entry.answerText == "3 June.\nSee her note.")  // a line break survives the round trip
    #expect(entry.answerSources == ["Wiki/People/Anna.md", "Notes/Meetings/Sync.md"])
    #expect(entry.answerConfidence == 0.85)
    #expect(answerer.questions == ["When is Anna's birthday?"])
    // And it reads back the same from the file, with the typed text untouched.
    let reread = try #require(pipeline.entries().first)
    #expect(reread == entry)
    #expect(reread.text == "When is Anna's birthday?")
    // Nothing was filed anywhere.
    #expect(try FileManager.default.contentsOfDirectory(atPath: vault.appendingPathComponent("Notes/Tasks").path).isEmpty)
}

@Test func anAnswerOfIDontKnowHasNoSources() async throws {
    let vault = try makeVault(); defer { try? FileManager.default.removeItem(at: vault) }
    let unknown = VaultAnswer(known: false, text: VaultAnswer.dontKnow, sources: [], confidence: 0.1)
    let entry = try await questionPipeline(vault, answerer: FakeAnswerer(.success(unknown))).capture("What's the wifi password?").entry
    #expect(entry.outcome == .answered && entry.answerSources.isEmpty && entry.answerText == VaultAnswer.dontKnow)
}

@Test func aFailedAnswerKeepsTheQuestionOpenWithANoticeAndCanBeRetried() async throws {
    let vault = try makeVault(); defer { try? FileManager.default.removeItem(at: vault) }
    let answerer = FakeAnswerer(.failure(.timedOut))
    let pipeline = questionPipeline(vault, answerer: answerer)
    let first = try await pipeline.capture("When is Anna's birthday?")
    #expect(first.problem == nil)  // the capture itself is fine
    #expect(first.entry.outcome == .questionOpen)
    #expect(first.entry.notice?.contains("Couldn't answer from your notes") == true && first.entry.notice?.contains("too long") == true)
    #expect(first.entry.answerText == nil)
    // Back online: try again. The answer replaces the open question and the notice goes away.
    answerer.response = .success(goodAnswer)
    let second = try await pipeline.answerQuestion(first.entry.id)
    #expect(second.entry.outcome == .answered && second.entry.notice == nil && second.entry.answerText == "3 June.\nSee her note.")
    // An answered one can't be answered again this way.
    do {
        _ = try await pipeline.answerQuestion(first.entry.id)
        Issue.record("should throw")
    } catch {
        #expect(error == .notWaiting(first.entry.id))
    }
}

@Test func withoutAnAnswererAQuestionStaysOpenAsBefore() async throws {
    let vault = try makeVault(); defer { try? FileManager.default.removeItem(at: vault) }
    let pipeline = questionPipeline(vault, answerer: nil)
    let entry = try await pipeline.capture("When is Anna's birthday?").entry
    #expect(entry.outcome == .questionOpen && entry.notice == nil)
    do {
        _ = try await pipeline.answerQuestion(entry.id)
        Issue.record("should throw")
    } catch {
        #expect(error == .io("Answering from the vault isn't set up."))
    }
}

@Test func onlyASureQuestionIsAnsweredNotATaskOrAnUnsureOne() async throws {
    let vault = try makeVault(); defer { try? FileManager.default.removeItem(at: vault) }
    let answerer = FakeAnswerer(.success(goodAnswer))
    // A task goes to the board, never to the answerer.
    let task = try await questionPipeline(vault, answerer: answerer, kind: .task).capture("call the dentist").entry
    #expect(task.outcome == .taskSuggested)
    // A question the classifier isn't sure about is asked about first (a follow-up), not answered.
    let unsure = try await questionPipeline(vault, answerer: answerer, kind: .question, confidence: 0.3).capture("hm, birthday?").entry
    #expect(unsure.outcome == .waitingForAnswer)
    #expect(answerer.questions.isEmpty)
}

@Test func theNoticeAndTheAnswerFieldsClearWhenTheOutcomeChanges() async throws {
    let vault = try makeVault(); defer { try? FileManager.default.removeItem(at: vault) }
    let pipeline = questionPipeline(vault, answerer: FakeAnswerer(.success(goodAnswer)))
    let entry = try await pipeline.capture("When is Anna's birthday?").entry
    let skipped = try await pipeline.skip(entry.id)
    #expect(skipped.outcome == .skipped)
    let text = try #require(read(vault, "Notes/Inbox/" + entry.id))
    #expect(!text.contains("answer:") && !text.contains("sources:") && !text.contains("answer_confidence:"))
    #expect(text.hasSuffix("When is Anna's birthday?"))
}

@Test func theAnswerSurvivesBeingReadAsAFileWrittenByHand() {
    let text = "---\ncaptured: 2026-11-26T13:05\noutcome: answered\nanswer: 'It is on 3 June: see Anna.'\nsources: |-\n  Wiki/People/Anna.md\n  Notes/Meetings/Sync.md\nanswer_confidence: '0.40'\n---\nQ?"
    let entry = InboxEntry.parse(id: "x.md", text: text)
    #expect(entry.outcome == .answered && entry.answerText == "It is on 3 June: see Anna.")
    #expect(entry.answerSources == ["Wiki/People/Anna.md", "Notes/Meetings/Sync.md"])
    #expect(entry.answerConfidence == 0.4)
}
