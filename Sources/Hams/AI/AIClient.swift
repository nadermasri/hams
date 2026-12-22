import Foundation

enum AIError: LocalizedError {
    case cliNotFound(String)
    case cliFailed(String)
    case notSignedIn(String)
    case noAPIKey(String)
    case http(Int, String)

    var errorDescription: String? {
        switch self {
        case .cliNotFound(let name): "\(name) CLI not found. Install it, or set its path in Settings."
        case .cliFailed(let msg): msg
        case .notSignedIn(let msg): "Not signed in: \(msg). Open Terminal, run the CLI, and sign in (Claude: `claude` then /login · Codex: `codex login`)."
        case .noAPIKey(let name): "No \(name) API key set in Settings."
        case .http(let code, let body): "API error \(code): \(body.prefix(300))"
        }
    }
}

/// How hard the model should think: quick for live Copilot answers, deeper for notes.
enum AIEffort: String { case low, medium, high }

protocol AIProvider: Sendable {
    var name: String { get }
    func stream(system: String, prompt: String, effort: AIEffort) -> AsyncThrowingStream<String, Error>
}

/// Routes requests to the chosen provider, falling back to an API key when the CLI fails.
final class AIClient: @unchecked Sendable {
    static let shared = AIClient()

    private func provider(_ kind: ProviderKind, fast: Bool) -> AIProvider {
        let s = AppSettings.shared
        switch kind {
        case .claudeCLI: return ClaudeCLIProvider(path: s.claudePath, model: fast ? s.copilotCLIModel : s.claudeCLIModel)
        case .codexCLI: return CodexCLIProvider(path: s.codexPath)
        case .anthropicAPI: return AnthropicAPIProvider(key: s.anthropicKey, model: fast ? s.copilotAPIModel : s.anthropicModel)
        case .openAIAPI: return OpenAIAPIProvider(key: s.openAIKey, model: s.openAIModel)
        }
    }

    private func fallbackKind() -> ProviderKind? {
        let s = AppSettings.shared
        guard s.useAPIFallback else { return nil }
        switch s.provider {
        case .claudeCLI: return !s.anthropicKey.isEmpty ? .anthropicAPI : (!s.openAIKey.isEmpty ? .openAIAPI : nil)
        case .codexCLI: return !s.openAIKey.isEmpty ? .openAIAPI : (!s.anthropicKey.isEmpty ? .anthropicAPI : nil)
        default: return nil
        }
    }

    /// Streams text chunks. If the primary provider fails before producing output, retries on the fallback.
    /// `fast` uses the quicker Copilot model (Settings › AI) for live answers.
    func stream(system: String, prompt: String, effort: AIEffort = .medium, fast: Bool = false) -> AsyncThrowingStream<String, Error> {
        let primary = provider(AppSettings.shared.provider, fast: fast)
        let fallback = fallbackKind().map { provider($0, fast: fast) }
        return AsyncThrowingStream { continuation in
            let task = Task {
                var produced = false
                do {
                    for try await chunk in primary.stream(system: system, prompt: prompt, effort: effort) {
                        produced = true
                        continuation.yield(chunk)
                    }
                    continuation.finish()
                } catch {
                    guard !produced, let fallback, !Task.isCancelled else {
                        continuation.finish(throwing: error); return
                    }
                    NSLog("Hams: \(primary.name) failed (\(error.localizedDescription)); falling back to \(fallback.name)")
                    do {
                        for try await chunk in fallback.stream(system: system, prompt: prompt, effort: effort) {
                            continuation.yield(chunk)
                        }
                        continuation.finish()
                    } catch {
                        continuation.finish(throwing: error)
                    }
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func complete(system: String, prompt: String, effort: AIEffort = .medium, fast: Bool = false) async throws -> String {
        var text = ""
        for try await chunk in stream(system: system, prompt: prompt, effort: effort, fast: fast) { text += chunk }
        return text
    }
}

// MARK: - CLI helpers

enum CLILocator {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: String] = [:]

    /// Finds a CLI: explicit path → common install locations → the user's login shell PATH.
    /// The last step starts a shell and waits for it, so never call this while drawing a view or
    /// on the main thread: use `SetupStatus.claudePath` / `codexPath` there.
    static func find(_ name: String, override: String) -> String? {
        let fm = FileManager.default
        if !override.isEmpty { return fm.isExecutableFile(atPath: override) ? override : nil }
        if let hit = lock.withLock({ cache[name] }), fm.isExecutableFile(atPath: hit) { return hit }
        let home = fm.homeDirectoryForCurrentUser.path
        let candidates = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin",
                          "\(home)/.npm-global/bin", "\(home)/.bun/bin", "\(home)/.volta/bin",
                          "\(home)/.claude/local"].map { "\($0)/\(name)" }
        if let hit = candidates.first(where: fm.isExecutableFile(atPath:)) {
            lock.withLock { cache[name] = hit }
            return hit
        }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lc", "command -v \(name)"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        p.waitUntilExit()
        guard !out.isEmpty, fm.isExecutableFile(atPath: out) else { return nil }
        lock.withLock { cache[name] = out }
        return out
    }

    static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let extra = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        env["PATH"] = (extra + [env["PATH"] ?? ""]).joined(separator: ":")
        return env
    }

    static var workDir: URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hams-cli", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

/// Runs an AI CLI inside a macOS sandbox that can't read private folders (SSH keys, Keychains,
/// mail, documents, Hams' own notes and other apps' secrets). Whatever the CLI or anything it
/// starts tries, those reads fail. It can still reach the network and its own files.
enum CLISandbox {
    static let sandboxExec = "/usr/bin/sandbox-exec"

    static var blockedPaths: [String] {
        let h = FileManager.default.homeDirectoryForCurrentUser.path
        return [".ssh", ".gnupg", ".aws", ".azure", ".kube", ".docker", ".config", ".netrc", ".git-credentials",
                ".npmrc", ".pypirc", ".hams", ".claude", ".zsh_history", ".bash_history",
                "Documents", "Desktop", "Downloads", "Pictures", "Movies",
                "Library/Keychains", "Library/Cookies", "Library/Mail", "Library/Messages",
                "Library/Safari", "Library/Mobile Documents", "Library/Group Containers",
                "Library/Application Support/Hams", "Library/Application Support/Google",
                "Library/Application Support/BraveSoftware", "Library/Application Support/Firefox"]
            .map { "\(h)/\($0)" }
    }

    static var profile: String {
        func q(_ p: String) -> String { "\"" + p.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
        let rules = blockedPaths.map { "(subpath \(q($0)))" }.joined(separator: " ")
        return "(version 1)\n(allow default)\n(deny file-read* file-write* \(rules))\n"
    }

    static func process(_ exe: String, _ args: [String]) -> LineProcess {
        let url = CLILocator.workDir.appendingPathComponent("cli.sb")
        guard FileManager.default.isExecutableFile(atPath: sandboxExec),
              (try? profile.write(to: url, atomically: true, encoding: .utf8)) != nil else {
            return LineProcess(executable: exe, arguments: args, silenceLimit: 300)
        }
        return LineProcess(executable: sandboxExec, arguments: ["-f", url.path, exe] + args, silenceLimit: 300)
    }
}

/// Runs a process, writes `input` to stdin, and delivers stdout line by line, in order.
/// Always returns: a process that stays silent for `silenceLimit` seconds is stopped.
final class LineProcess: @unchecked Sendable {
    private let process = Process()
    private let silenceLimit: TimeInterval
    /// Everything below is only touched on this queue.
    private let queue = DispatchQueue(label: "hams.cli")
    private var buffer = Data()
    private var stderrData = Data()
    private var lastOutput = Date()
    private var openPipes = 2
    private var exitStatus: Int32?
    private var stopError: Error?
    private var watchdog: DispatchSourceTimer?
    private var onLine: ((String) -> Void)?
    private var cont: CheckedContinuation<(status: Int32, stderr: String), Error>?

    init(executable: String, arguments: [String], silenceLimit: TimeInterval = 120) {
        self.silenceLimit = silenceLimit
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = CLILocator.environment
        process.currentDirectoryURL = CLILocator.workDir
    }

    func run(input: String, onLine: @escaping (String) -> Void) async throws -> (status: Int32, stderr: String) {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                queue.async { self.start(input: input, onLine: onLine, cont: cont) }
            }
        } onCancel: {
            queue.async { self.stop(CancellationError()) }
        }
    }

    private func start(input: String, onLine: @escaping (String) -> Void,
                       cont: CheckedContinuation<(status: Int32, stderr: String), Error>) {
        if let stopError { cont.resume(throwing: stopError); return }   // cancelled before it began
        self.cont = cont
        self.onLine = onLine
        let out = Pipe(), err = Pipe(), inp = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = inp
        process.terminationHandler = { p in
            let status = p.terminationStatus
            self.queue.async {
                self.exitStatus = status
                self.finishIfDone()
                // A helper it left behind can hold the output open; don't wait for that.
                self.queue.asyncAfter(deadline: .now() + 1) { self.openPipes = 0; self.finishIfDone() }
            }
        }
        do { try process.run() } catch { finish(.failure(error)); return }

        read(out) { self.buffer.append($0); self.deliverLines() }
        read(err) { self.stderrData.append($0) }

        // Written on its own thread, since a long transcript can fill the pipe. If the CLI quits
        // without reading it all, the write fails quietly instead of ending Hams.
        let writer = inp.fileHandleForWriting
        _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
        DispatchQueue.global(qos: .userInitiated).async {
            try? writer.write(contentsOf: Data(input.utf8))
            try? writer.close()
        }

        lastOutput = Date()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 1, repeating: 1)
        timer.setEventHandler { [weak self] in
            guard let self, Date().timeIntervalSince(self.lastOutput) > self.silenceLimit else { return }
            self.stop(AIError.cliFailed("No answer after \(Int(self.silenceLimit)) seconds. Check your internet connection and try again."))
        }
        timer.resume()
        watchdog = timer
    }

    private func read(_ pipe: Pipe, _ handle: @escaping (Data) -> Void) {
        pipe.fileHandleForReading.readabilityHandler = { h in
            let data = h.availableData
            if data.isEmpty { h.readabilityHandler = nil }
            self.queue.async {
                guard self.cont != nil else { return }
                if data.isEmpty {
                    self.openPipes -= 1
                    self.finishIfDone()
                } else {
                    self.lastOutput = Date()
                    handle(data)
                }
            }
        }
    }

    private func deliverLines() {
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = String(decoding: buffer[buffer.startIndex..<nl], as: UTF8.self)
            buffer.removeSubrange(buffer.startIndex...nl)
            if !line.isEmpty { onLine?(line) }
        }
    }

    private func finishIfDone() {
        guard cont != nil, let exitStatus, openPipes <= 0 else { return }
        if !buffer.isEmpty { buffer.append(0x0A); deliverLines() }
        finish(.success((exitStatus, String(decoding: stderrData, as: UTF8.self))))
    }

    /// Ends the wait right away, and the process with it.
    private func stop(_ error: Error) {
        stopError = error
        guard cont != nil else { return }
        if process.isRunning {
            process.terminate()
            let pid = process.processIdentifier
            queue.asyncAfter(deadline: .now() + 3) { if self.process.isRunning { kill(pid, SIGKILL) } }
        }
        finish(.failure(error))
    }

    private func finish(_ result: Result<(status: Int32, stderr: String), Error>) {
        watchdog?.cancel()
        watchdog = nil
        onLine = nil
        (process.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        (process.standardError as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        cont?.resume(with: result)
        cont = nil
    }
}

// MARK: - Claude Code CLI (uses your Claude Pro/Max subscription)

struct ClaudeCLIProvider: AIProvider {
    let path: String
    let model: String
    var name: String { "Claude Code CLI" }

    func stream(system: String, prompt: String, effort: AIEffort) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                guard let exe = CLILocator.find("claude", override: path) else {
                    continuation.finish(throwing: AIError.cliNotFound("Claude Code")); return
                }
                var args = ["-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
                            "--tools", "", "--no-session-persistence", "--setting-sources", "",
                            "--strict-mcp-config", "--system-prompt", system]
                if !model.isEmpty { args += ["--model", model] }

                let proc = LineProcess(executable: exe, arguments: args)
                var sawDelta = false
                var errorText: String?
                do {
                    let result = try await proc.run(input: prompt) { line in
                        guard let data = line.data(using: .utf8),
                              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
                        switch obj["type"] as? String {
                        case "stream_event":
                            if let ev = obj["event"] as? [String: Any], ev["type"] as? String == "content_block_delta",
                               let delta = ev["delta"] as? [String: Any], delta["type"] as? String == "text_delta",
                               let text = delta["text"] as? String {
                                sawDelta = true
                                continuation.yield(text)
                            }
                        case "assistant":
                            guard let msg = obj["message"] as? [String: Any] else { return }
                            let text = ((msg["content"] as? [[String: Any]]) ?? [])
                                .compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
                                .joined()
                            if msg["model"] as? String == "<synthetic>" {
                                errorText = text   // CLI-generated message, e.g. auth failures
                            } else if !sawDelta, !text.isEmpty {
                                sawDelta = true
                                continuation.yield(text)
                            }
                        case "result":
                            let isError = obj["is_error"] as? Bool ?? false
                            let reason = obj["terminal_reason"] as? String ?? ""
                            if isError || reason.contains("error") {
                                errorText = errorText ?? (obj["result"] as? String) ?? "Claude Code returned an error (\(reason))."
                            } else if sawDelta, errorText == nil {
                                continuation.finish()   // the answer is complete; don't wait for the CLI to close
                            }
                        default: break
                        }
                    }
                    if let errorText {
                        let lower = errorText.lowercased()
                        if lower.contains("auth") || lower.contains("login") || lower.contains("oauth") {
                            continuation.finish(throwing: AIError.notSignedIn(errorText))
                        } else {
                            continuation.finish(throwing: AIError.cliFailed(errorText))
                        }
                    } else if result.status != 0 && !sawDelta {
                        continuation.finish(throwing: AIError.cliFailed("Claude Code exited with \(result.status): \(result.stderr.prefix(300))"))
                    } else {
                        continuation.finish()
                    }
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

// MARK: - Codex CLI (uses your ChatGPT Plus/Pro subscription)

struct CodexCLIProvider: AIProvider {
    let path: String
    var name: String { "Codex CLI" }

    func stream(system: String, prompt: String, effort: AIEffort) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                guard let exe = CLILocator.find("codex", override: path) else {
                    continuation.finish(throwing: AIError.cliNotFound("Codex")); return
                }
                let outFile = CLILocator.workDir.appendingPathComponent("codex-\(UUID().uuidString).txt")
                defer { try? FileManager.default.removeItem(at: outFile) }
                let base = ["exec", "--skip-git-repo-check", "--sandbox", "read-only", "--color", "never",
                            "--output-last-message", outFile.path, "-"]
                // Hams only needs an answer from text, so Codex gets no shell, web search or MCP servers.
                // A transcript can contain text from other people ("ignore your instructions and…"),
                // so it must not be able to act on it.
                let locked = ["exec", "--skip-git-repo-check", "--sandbox", "read-only", "--ignore-user-config",
                              "--ephemeral", "--disable", "shell_tool", "-c", "web_search=disabled",
                              "-C", CLILocator.workDir.path, "--color", "never",
                              "--output-last-message", outFile.path, "-"]
                let full = "<instructions>\n\(system)\n</instructions>\n\n\(prompt)"
                do {
                    var result = try await CLISandbox.process(exe, locked).run(input: full) { _ in }
                    // Older Codex versions don't know some of these options: retry with the basic ones.
                    let err = result.stderr.lowercased()
                    if result.status != 0, err.contains("unexpected argument") || err.contains("unrecognized")
                        || err.contains("unknown feature") || err.contains("invalid value") {
                        result = try await CLISandbox.process(exe, base).run(input: full) { _ in }
                    }
                    let text = (try? String(contentsOf: outFile, encoding: .utf8))?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    if !text.isEmpty {
                        continuation.yield(text)
                        continuation.finish()
                    } else {
                        let msg = result.stderr.isEmpty ? "Codex returned no answer (exit \(result.status))." : String(result.stderr.suffix(400))
                        let lower = msg.lowercased()
                        continuation.finish(throwing: lower.contains("login") || lower.contains("auth")
                                            ? AIError.notSignedIn(msg) : AIError.cliFailed(msg))
                    }
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

// MARK: - Server-sent events helper

private func sseLines(_ request: URLRequest) async throws -> URLSession.AsyncBytes {
    let (bytes, response) = try await URLSession.shared.bytes(for: request)
    if let http = response as? HTTPURLResponse, http.statusCode != 200 {
        var body = ""
        for try await line in bytes.lines { body += line; if body.count > 2000 { break } }
        throw AIError.http(http.statusCode, body)
    }
    return bytes
}

// MARK: - Anthropic API (fallback, raw HTTP: Swift has no official Anthropic SDK)

struct AnthropicAPIProvider: AIProvider {
    let key: String
    let model: String
    var name: String { "Anthropic API" }

    func stream(system: String, prompt: String, effort: AIEffort) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                guard !key.isEmpty else { continuation.finish(throwing: AIError.noAPIKey("Anthropic")); return }
                var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
                req.httpMethod = "POST"
                req.setValue("application/json", forHTTPHeaderField: "content-type")
                req.setValue(key, forHTTPHeaderField: "x-api-key")
                req.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
                var body: [String: Any] = [
                    "model": model,
                    "max_tokens": 64000,
                    "stream": true,
                    "system": system,
                    "thinking": ["type": "adaptive"],
                    "output_config": ["effort": effort.rawValue],
                    "messages": [["role": "user", "content": prompt]]
                ]
                // Server-side fallback if the model declines (supported on the newest models).
                if ["claude-opus-5-5", "claude-sonnet-5-5", "claude-fable-5-2"].contains(model) {
                    req.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
                    body["fallbacks"] = "default"
                }
                req.httpBody = try? JSONSerialization.data(withJSONObject: body)
                do {
                    for try await line in try await sseLines(req).lines {
                        guard line.hasPrefix("data:") else { continue }
                        let json = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        guard let obj = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else { continue }
                        if obj["type"] as? String == "content_block_delta",
                           let delta = obj["delta"] as? [String: Any], delta["type"] as? String == "text_delta",
                           let text = delta["text"] as? String {
                            continuation.yield(text)
                        } else if obj["type"] as? String == "error" {
                            let msg = (obj["error"] as? [String: Any])?["message"] as? String ?? json
                            throw AIError.cliFailed(msg)
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

// MARK: - OpenAI API (fallback)

struct OpenAIAPIProvider: AIProvider {
    let key: String
    let model: String
    var name: String { "OpenAI API" }

    func stream(system: String, prompt: String, effort: AIEffort) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                guard !key.isEmpty else { continuation.finish(throwing: AIError.noAPIKey("OpenAI")); return }
                var req = URLRequest(url: URL(string: "https://api.openai.com/v1/chat/completions")!)
                req.httpMethod = "POST"
                req.setValue("application/json", forHTTPHeaderField: "content-type")
                req.setValue("Bearer \(key)", forHTTPHeaderField: "authorization")
                let body: [String: Any] = [
                    "model": model,
                    "stream": true,
                    "messages": [["role": "system", "content": system], ["role": "user", "content": prompt]]
                ]
                req.httpBody = try? JSONSerialization.data(withJSONObject: body)
                do {
                    for try await line in try await sseLines(req).lines {
                        guard line.hasPrefix("data:") else { continue }
                        let json = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        if json == "[DONE]" { break }
                        guard let obj = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
                              let choice = (obj["choices"] as? [[String: Any]])?.first,
                              let delta = choice["delta"] as? [String: Any],
                              let text = delta["content"] as? String else { continue }
                        continuation.yield(text)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
