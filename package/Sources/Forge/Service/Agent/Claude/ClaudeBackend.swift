//
//  ClaudeBackend.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

struct ClaudeBackend: CompactingBackend {
    // MARK: - Property
    /// The options this backend writes itself, for the prompt, the model, the
    /// output it reads, the conversation and the hooks.
    static let ownOptions: Set<String> = [
        "-p", "--print", "--", "--model", "--input-format", "--output-format", "--session-id", "--resume", "--settings"
    ]
    
    /// The variables claude runs with where the agent does not set them.
    ///
    /// By itself claude reads a file named after an `@` in the prompt into the message, whatever
    /// the permission says.
    private static let ownEnvironment = ["CLAUDE_CODE_DISABLE_FILE_MENTIONS": "1"]
    
    /// What claude writes to stderr when `--resume` names a conversation it does not have.
    private static let missingConversation = "No conversation found with session ID"
    
    let executable: String
    let translator: ClaudeTranslator
    /// Where the hooks of the processes this backend starts come back to; nil
    /// where its turns run without hooks.
    let hooks: BackendHookRelay?
    /// The one-hour prompt cache claude code writes its conversations to.
    let cacheLifetime: Duration? = .seconds(3600)
    
    // MARK: - Initializer
    init(
        executable: String = "claude",
        translator: ClaudeTranslator = ClaudeTranslator(),
        hooks: BackendHookRelay? = nil
    ) {
        self.executable = executable
        self.translator = translator
        self.hooks = hooks
    }
    
    // MARK: - Public
    static func validateSuccessfulProtocol(_ parsed: StreamParseResult, turn: Int? = nil) throws {
        let location = turn.map { turn in " (turn \(turn))" } ?? ""
        
        guard parsed.malformedLineCount == 0 else {
            throw BackendProtocolViolation(
                "claude emitted \(parsed.malformedLineCount) malformed stream"
                    + " frame(s)\(location)"
            )
        }
        
        guard parsed.sawTerminalResult else {
            throw BackendProtocolViolation(
                "claude successful turn omitted its terminal result envelope\(location)"
            )
        }
    }
    
    static func failureDetail(stderr: String, stdout: String) -> String {
        let error = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        
        if !error.isEmpty { return String(error.prefix(300)) }
        
        let detail = ResponseExtract.text(Diagnostics.lastLine(stdout))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        
        return String(detail.prefix(300))
    }
    
    /// Without a `user` claude reads the prompt from its `stream-json` input.
    static func buildArguments(
        configuration: ClaudeAgentConfiguration,
        user: String?,
        outputFormat: String,
        session: [String] = [],
        extra: [String]
    ) -> [String] {
        var arguments: [String] = ["--print"]
        
        if user == nil { arguments += ["--input-format", "stream-json"] }
        
        if let model = configuration.model { arguments += ["--model", model] }
        
        arguments += session
        
        arguments += ["--output-format", outputFormat]
        
        arguments += configuration.permissionArguments
        arguments += extra
        
        // Past `--` a prompt is one whatever it begins with.
        if let user { arguments += ["--", user] }
        
        return arguments
    }
    
    func validate(_ agent: Agent) throws { _ = try translator.translate(agent) }
    
    func validate(_ attachments: [Attachment]) throws { try BackendKind.claudeCLI.validate(attachments) }
    
    func invoke(_ invocation: AgentInvocation) async throws -> BackendResponse {
        let native = try translator.translate(invocation.agent)
        let claudeSession = invocation.session as? ClaudeSession
        let index = claudeSession?.turnIndex ?? 0
        let started = ContinuousClock.now
        
        try Task.checkCancellation()
        
        let output = try await run(
            ClaudeUserMessage(prompt: invocation.prompt, attachments: invocation.attachments),
            in: claudeSession,
            configuration: native,
            toolCalls: invocation.toolCalls,
            onEvent: invocation.onEvent
        )
        let parsed = output.parsed
        let toolEvents = parsed.toolEvents
        
        for (sequence, event) in toolEvents.enumerated() {
            await AgentEventLog.tool(
                invocationID: invocation.id,
                model: invocation.agent.model?.displayName,
                turn: index,
                sequence: sequence,
                name: event.name,
                input: event.input,
                result: event.result,
                isError: event.isError,
                durationMilliseconds: event.durationMs,
                startedAt: event.startedAt,
                completedAt: event.completedAt
            )
        }
        
        try Self.validateSuccessfulProtocol(parsed, turn: index)
        
        let text = parsed.finalText
        let usage = parsed.usage?.agentUsage
        claudeSession?.turnIndex = index + 1
        
        let durationMs = (ContinuousClock.now - started).milliseconds
        
        return BackendResponse(
            text: text,
            usage: (usage?.isEmpty ?? true) ? nil : usage,
            toolEvents: toolEvents,
            stdoutLength: output.stdoutLength,
            durationMs: durationMs,
            contextTokens: parsed.contextTokens,
            isCompacted: parsed.sawCompaction
        )
    }
    
    func openSession() -> any BackendSession {
        ClaudeSession(sessionID: UUID().uuidString)
    }
    
    func record(of session: any BackendSession) throws -> JSONValue {
        guard let session = session as? ClaudeSession else {
            throw BackendSessionNotKept("the session is not one claude opened")
        }
        
        return [
            "session_id": .string(session.sessionID),
            "turn_index": .int(session.turnIndex),
            "established": .bool(session.established)
        ]
    }
    
    func session(from record: JSONValue) throws -> any BackendSession {
        guard
            let sessionID = record["session_id"]?.stringValue,
            let turnIndex = record["turn_index"]?.intValue
        else {
            throw BackendSessionNotKept("the record does not name a claude session")
        }
        
        // A record that does not say is of a conversation claude has.
        return ClaudeSession(
            sessionID: sessionID,
            turnIndex: turnIndex,
            established: record["established"]?.boolValue ?? true
        )
    }
    
    func compact(
        _ session: any BackendSession,
        turn: @Sendable (String) async throws -> BackendResponse
    ) async throws -> BackendResponse {
        try await turn("/compact")
    }
    
    // MARK: - Private
    /// One claude process over the session's conversation, and what it wrote.
    /// A turn outside a session runs in a conversation of its own. Its tools
    /// run between Forge's hooks where someone observes them.
    private func run(
        _ message: ClaudeUserMessage,
        in session: ClaudeSession?,
        configuration: ClaudeAgentConfiguration,
        toolCalls: (any ToolCallObserving)?,
        onEvent: AgentInvocation.EventHandler?
    ) async throws -> (parsed: StreamParseResult, stdoutLength: Int) {
        guard let toolCalls, let hooks else {
            return try await run(
                message,
                in: session,
                configuration: configuration,
                settings: nil,
                toolCalls: nil,
                onEvent: onEvent
            )
        }
        
        let hook = hooks.register { payload in await ClaudeToolHook(toolCalls: toolCalls).answer(payload) }
        
        defer { hooks.remove(hook) }
        
        return try await run(
            message,
            in: session,
            configuration: configuration,
            settings: try ClaudeToolHook.settings(command: hooks.command(of: hook)),
            toolCalls: toolCalls,
            onEvent: onEvent
        )
    }
    
    private func run(
        _ message: ClaudeUserMessage,
        in session: ClaudeSession?,
        configuration: ClaudeAgentConfiguration,
        settings: String?,
        toolCalls: (any ToolCallObserving)?,
        onEvent: AgentInvocation.EventHandler?
    ) async throws -> (parsed: StreamParseResult, stdoutLength: Int) {
        let sessionID = session?.sessionID ?? UUID().uuidString
        let index = session?.turnIndex ?? 0
        let established = session?.established ?? false
        // An argument holds text alone, so a prompt with attachments goes by stdin.
        let input = message.attachments.isEmpty ? nil : try message.line()
        let arguments = Self.buildArguments(
            configuration: configuration,
            user: input == nil ? message.prompt : nil,
            outputFormat: "stream-json",
            session: established ? ["--resume", sessionID] : ["--session-id", sessionID],
            extra: ["--verbose"] + (settings.map { settings in ["--settings", settings] } ?? [])
        )
        let reader = StreamJSON.Reader { event in
            onEvent?(event)
            
            // claude runs no hook at the end of a call its permission rules
            // refuse, and writes a call's result once its hooks are over: a
            // result read is the end of a call no hook told the end of. The
            // reader does not wait for the handler.
            guard let toolCalls, case let .toolEnded(use, outcome) = event else { return }
            
            Task { try? await toolCalls.toolDidEnd(id: use.id, outcome: outcome) }
        }
        let lineHandler: Subprocess.StdoutLineHandler = { (frame: Data, at: Date) in
            reader.feed(frame: frame, at: at)
        }
        let result = try await Subprocess.run(
            executable: executable,
            arguments: arguments,
            cwd: configuration.workingDirectory,
            environment: Self.ownEnvironment.merging(configuration.environment) { _, given in given },
            stdin: input ?? "",
            onStdoutLine: lineHandler
        )
        
        await toolCalls?.processDidEnd()
        
        session?.established = true
        
        try Task.checkCancellation()
        
        guard result.exitCode == 0 else {
            let exit = BackendNonzeroExit(
                "claude exit \(result.exitCode) (turn \(index)):"
                    + " \(Self.failureDetail(stderr: result.stderr, stdout: result.stdout))",
                exitCode: result.exitCode,
                stderr: result.stderr,
                stdout: result.stdout
            )
            
            if established, result.stderr.contains(Self.missingConversation) {
                throw BackendSessionLost(
                    "claude has no conversation for session \(sessionID) (turn \(index))",
                    exit: exit
                )
            }
            
            throw exit
        }
        
        return (reader.snapshot(), result.stdout.count)
    }
}
