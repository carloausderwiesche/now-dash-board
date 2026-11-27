// Talking to the `claude` command-line tool, the pure part (ADR 0015): what
// to type, and how to read what comes back. Nothing here starts a process;
// `ClaudeCLIClassifier` (below) does that through a `ProcessRunning`, so all
// of it can be tested with a fake.
//
// Flags: https://code.claude.com/docs/en/headless and
// https://code.claude.com/docs/en/cli-reference. Only `--tools ""` and
// `--safe-mode` were confirmed by actually running them (the spike script);
// the rest is from those pages.

import Foundation

/// Everything one classification needs.
public struct CaptureInput: Sendable, Equatable {
    public var text: String
    public var today: Date
    public var timeZone: TimeZone
    public var categoryIds: [String]
    /// The folder tree from `VaultMap.render`, or empty.
    public var vaultMap: String
    /// The contents of `_vault-guide.md`, if any.
    public var vaultGuide: String?
    /// For a follow-up: the question the person was asked (if we have it) and what they answered.
    public var question: String?
    public var answer: String?

    public init(
        text: String, today: Date = Date(), timeZone: TimeZone = .current, categoryIds: [String],
        vaultMap: String = "", vaultGuide: String? = nil, question: String? = nil, answer: String? = nil
    ) {
        self.question = question
        self.answer = answer
        self.text = text
        self.today = today
        self.timeZone = timeZone
        self.categoryIds = categoryIds
        self.vaultMap = vaultMap
        self.vaultGuide = vaultGuide
    }

    /// The prompt for the classifier (spec 7).
    public var prompt: String {
        CapturePrompt.build(
            text: text, today: today, timeZone: timeZone, categoryIds: categoryIds, vaultMap: vaultMap, vaultGuide: vaultGuide,
            question: question, answer: answer)
    }
}

/// Why a classification failed. Every case has a sentence a person can read.
public enum ClassifierError: Error, Equatable, LocalizedError {
    case cliNotFound
    /// The tool ran and said it failed (`is_error`). The text is what it said.
    case cliReportedError(String)
    case timedOut
    /// The task was cancelled while the tool ran.
    case cancelled
    /// The tool quit with an error code. `stderr` is cut short.
    case nonZeroExit(code: Int32, stderr: String)
    /// The tool answered, but not in the shape we asked for (text, cut-off JSON).
    case unreadableOutput(String)
    case noStructuredOutput
    /// The answer was JSON but failed our checks (`CaptureResult.decode`).
    case invalidResult(String)

    public var errorDescription: String? {
        switch self {
        case .cliNotFound:
            "The claude command-line tool wasn't found. Install it, or set its path in the settings."
        case .cliReportedError(let text): "Claude reported an error: \(text)"
        case .timedOut: "Claude took too long to answer."
        case .cancelled: "The classification was cancelled."
        case .nonZeroExit(let code, let stderr):
            stderr.isEmpty ? "Claude stopped with error code \(code)." : "Claude stopped with error code \(code): \(stderr)"
        case .unreadableOutput(let preview): "Claude's answer couldn't be read: \(preview)"
        case .noStructuredOutput: "Claude's answer had no result in it."
        case .invalidResult(let why): "Claude's answer can't be used: \(why)"
        }
    }
}

/// What the tool reports about the call besides the answer. All optional:
/// it's for looking at, never needed.
public struct ClassifierDiagnostics: Equatable, Sendable {
    public var totalCostUSD: Double?
    public var inputTokens: Int?
    public var outputTokens: Int?
    public var durationMs: Int?
}

public enum ClaudeCLI {
    /// The arguments, in this order (ADR 0015):
    ///
    ///     -p <prompt> --output-format json --json-schema <schema>
    ///     --no-session-persistence --tools "" --safe-mode
    ///
    /// No `--bare` (it skips the subscription login) and no `--model` (the
    /// tool's default model). The schema is compact JSON on one line.
    ///
    /// Swift note: this is an array of separate strings, not one line of
    /// text. A process gets its arguments one by one, so no quoting is
    /// needed and a quote typed in a capture can't change the command.
    public static func arguments(for input: CaptureInput) -> [String] {
        arguments(prompt: input.prompt, schema: CaptureSchema.make(categoryIds: input.categoryIds))
    }

    /// The same arguments for any prompt and any answer schema (the vault tidy-up uses them too).
    public static func arguments(prompt: String, schema: JSONValue) -> [String] {
        [
            "-p", prompt,
            "--output-format", "json",
            "--json-schema", schema.jsonString(),
            "--no-session-persistence",
            "--tools", "",
            "--safe-mode",
        ]
    }

    /// The tools the answering run may use: reading and searching, nothing else (ADR 0021).
    public static let readOnlyTools = ["Read", "Grep", "Glob"]

    /// What the answering run may not read even though it is inside the vault: the app's hidden history (copies
    /// of old notes), Obsidian's settings, and then **every** hidden file or folder at any depth (`.git` can hold a
    /// token in a remote URL, `.env`, `.trash`, `.claude`…). The first two are named on their own as well, so
    /// they stay refused if the general patterns ever behave differently in a new version of the tool.
    public static let deniedReads = ["Read(./.nowboard/**)", "Read(./.obsidian/**)", "Read(**/.*/**)", "Read(**/.*)"]

    /// Arguments for a run that reads the vault itself (the folder the tool runs in must be the vault):
    ///
    ///     -p <prompt> --output-format json --json-schema <schema> --no-session-persistence
    ///     --tools Read,Grep,Glob --allowedTools Read(./**) Grep(./**) Glob(./**)
    ///     --disallowedTools <deniedReads> --permission-mode dontAsk --safe-mode
    ///
    /// Why each part (measured in ADR 0021): `--tools` leaves the tool no way to write, run a command or
    /// reach the network. The `./**` rules limit even reading to the vault: with a bare `Read` the tool
    /// read `/etc/hosts` and folders next to the vault when asked to. `dontAsk` turns every other
    /// request into a refusal, since nobody is there to click Allow.
    public static func readOnlyArguments(prompt: String, schema: JSONValue) -> [String] {
        [
            "-p", prompt,
            "--output-format", "json",
            "--json-schema", schema.jsonString(),
            "--no-session-persistence",
            "--tools", readOnlyTools.joined(separator: ","),
            "--allowedTools",
        ] + readOnlyTools.map { "\($0)(./**)" } + [
            "--disallowedTools",
        ] + deniedReads + [
            "--permission-mode", "dontAsk",
            "--safe-mode",
        ]
    }

    /// A reading of the tool's output.
    public struct Parsed: Equatable, Sendable {
        public var result: CaptureResult
        public var diagnostics: ClassifierDiagnostics
    }

    /// Reads what the tool printed: one JSON object, or a list whose last
    /// `"type": "result"` entry counts. Errors say what was wrong.
    public static func parse(_ stdout: Data, categoryIds: [String]) throws(ClassifierError) -> Parsed {
        let (answer, diagnostics) = try structuredOutput(stdout)
        let result: CaptureResult
        do {
            result = try CaptureResult.decode(answer, categoryIds: categoryIds)
        } catch {
            // `decode` only throws `CaptureError.invalidResult`; the message is what we want.
            throw .invalidResult(error.errorDescription ?? "unknown")
        }
        return Parsed(result: result, diagnostics: diagnostics)
    }

    /// The tool's own error, if the output says one (`is_error`): its text, else the subtype.
    public static func errorMessage(in stdout: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: stdout), let final = finalObject(object),
            final["is_error"] as? Bool == true
        else { return nil }
        return (final["result"] as? String)?.trimmedOrNil ?? (final["subtype"] as? String) ?? "unknown error"
    }

    /// The `result` entry of one object or of a list.
    private static func finalObject(_ object: Any) -> [String: Any]? {
        if let one = object as? [String: Any] { return one }
        if let list = object as? [Any] {
            return list.last(where: { ($0 as? [String: Any])?["type"] as? String == "result" }) as? [String: Any]
        }
        return nil
    }

    /// The answer object (`structured_output`) of the tool's output, and what it reported about the call.
    /// Errors say what was wrong. Whoever asked checks the answer's content itself.
    public static func structuredOutput(_ stdout: Data) throws(ClassifierError) -> (answer: Data, diagnostics: ClassifierDiagnostics) {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: stdout)
        } catch {
            throw .unreadableOutput(preview(of: stdout))
        }
        let final: [String: Any]
        if let one = object as? [String: Any] {
            final = one
        } else if let list = object as? [Any],
            let last = list.last(where: { ($0 as? [String: Any])?["type"] as? String == "result" }) as? [String: Any]
        {
            final = last
        } else {
            throw .unreadableOutput(preview(of: stdout))
        }

        if final["is_error"] as? Bool == true {
            let text = (final["result"] as? String)?.trimmedOrNil ?? (final["subtype"] as? String) ?? "unknown error"
            throw .cliReportedError(text)
        }
        // `structured_output` is where `--json-schema` puts the answer.
        // (`result` holds the same thing as text, but only this field is a checked object.)
        guard let structured = final["structured_output"], !(structured is NSNull),
            JSONSerialization.isValidJSONObject(structured)
        else { throw .noStructuredOutput }
        let answer: Data
        do {
            answer = try JSONSerialization.data(withJSONObject: structured)
        } catch {
            throw .noStructuredOutput
        }

        let usage = final["usage"] as? [String: Any]
        let diagnostics = ClassifierDiagnostics(
            totalCostUSD: (final["total_cost_usd"] as? NSNumber)?.doubleValue,
            inputTokens: (usage?["input_tokens"] as? NSNumber)?.intValue,
            outputTokens: (usage?["output_tokens"] as? NSNumber)?.intValue,
            durationMs: (final["duration_ms"] as? NSNumber)?.intValue)
        return (answer, diagnostics)
    }

    /// The start of some output as text, for error messages.
    static func preview(of data: Data, limit: Int = 200) -> String {
        let text = String(decoding: data.prefix(limit * 4), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return "(nothing)" }
        return text.count > limit ? String(text.prefix(limit)) + "…" : text
    }
}
