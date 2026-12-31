//
//  CodexBackend.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

struct CodexBackend: InstallationReportingBackend {
    // MARK: - Property
    // The options, and the keys and tables of codex's config, this backend writes itself.
    private static let ownOptions: Set<String> = ["--model", "--json", "--image", "-i"]
    private static let ownKeys: Set<Substring> = ["model_reasoning_effort"]
    private static let ownTables: Set<Substring> = ["hooks", "shell_environment_policy"]
    // What codex says of a resume whose thread it has no record of.
    private static let missingThread = "no rollout found for thread id"
    
    let executable: String
    let translator: CodexTranslator
    /// Where the hooks of the processes this backend starts come back to; nil
    /// where its turns run without hooks.
    let hooks: BackendHookRelay?
    
    // MARK: - Initializer
    init(
        executable: String = "codex",
        translator: CodexTranslator = CodexTranslator(),
        hooks: BackendHookRelay? = nil
    ) {
        self.executable = executable
        self.translator = translator
        self.hooks = hooks
    }
    
    // MARK: - Public
    /// The option or the config key an argument spells, where this backend writes it itself.
    static func ownOption(_ argument: String) -> String? {
        if ownOptions.contains(argument) { return argument }
        
        // A config override is `<key>=<value>`, its key a path of tables.
        guard
            let key = argument.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).first,
            key.count < argument.count,
            let table = key.split(separator: ".").first,
            ownKeys.contains(key) || ownTables.contains(table)
        else {
            return nil
        }
        
        return String(key)
    }
    
    static func validateSuccessfulProtocol(_ result: CodexEventStreamResult) throws {
        guard result.malformedLineCount == 0 else {
            throw BackendProtocolViolation(
                "codex emitted \(result.malformedLineCount) malformed JSONL event(s)"
            )
        }
        
        guard result.sawThreadStarted, result.threadIdentifier?.isEmpty == false else {
            throw BackendProtocolViolation(
                "codex successful turn omitted thread.started with a thread_id"
            )
        }
        
        guard result.sawAgentMessage else {
            throw BackendProtocolViolation(
                "codex successful turn omitted a completed agent_message"
            )
        }
        
        guard result.sawTurnCompleted else {
            throw BackendProtocolViolation("codex successful turn omitted turn.completed")
        }
    }
    
    static func arguments(
        agentArguments: [String],
        images: [String] = [],
        resume threadIdentifier: String?
    ) -> [String] {
        var arguments = ["exec"]
        
        if threadIdentifier != nil { arguments.append("resume") }
        
        // `--image` takes every word up to the next option, so one stands after it.
        arguments += images.flatMap { path in ["--image", path] }
        
        arguments += ["--json", "--skip-git-repo-check"]
        arguments += agentArguments
        
        if let threadIdentifier { arguments.append(threadIdentifier) }
        
        arguments.append("-")
        
        return arguments
    }
    
    static func failureDetail(stderr: String, stdout: String) -> String {
        let error = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        
        if !error.isEmpty { return String(error.prefix(300)) }
        
        return String(Diagnostics.lastLine(stdout).prefix(300))
    }
    
    func validate(_ agent: Agent) throws { _ = try translator.translate(agent) }
    
    func validate(_ attachments: [Attachment]) throws { try BackendKind.codex.validate(attachments) }
    
    func openSession() -> any BackendSession { CodexSession() }
    
    func probeInstallation(timeout: Duration) async throws -> BackendInstallation {
        try await ProviderProbe.probeVersion(executable: executable, timeout: timeout)
    }
    
    func record(of session: any BackendSession) throws -> JSONValue {
        guard let session = session as? CodexSession else {
            throw BackendSessionNotKept("the session is not one codex opened")
        }
        
        return try JSONValue(
            encoding: CodexSessionRecord(
                threadIdentifier: session.threadIdentifier,
                turnIndex: session.turnIndex,
                usage: session.cumulativeUsage,
                rolloutPath: session.rolloutPath
            )
        )
    }
    
    func session(from record: JSONValue) throws -> any BackendSession {
        guard
            case let .object(fields) = record,
            fields["session_id"] == nil,
            fields["conversation_id"] == nil,
            fields["messages"] == nil,
            let decoded: CodexSessionRecord = try? record.decoded(),
            decoded.turnIndex == 0 || decoded.threadIdentifier != nil
        else {
            throw BackendSessionNotKept("the record does not name a codex session")
        }
        
        return CodexSession(
            threadIdentifier: decoded.threadIdentifier,
            turnIndex: decoded.turnIndex,
            cumulativeUsage: decoded.usage,
            rolloutPath: decoded.rolloutPath
        )
    }
    
    func invoke(_ invocation: AgentInvocation) async throws -> BackendResponse {
        let native = try translator.translate(invocation.agent)
        // The turn that writes a summary is the wait a compaction costs.
        let agentArguments = translator.agentArguments(
            configuration: native,
            effort: invocation.isSummaryRequest ? "low" : nil
        )
        
        try Task.checkCancellation()
        
        let images = invocation.attachments.isEmpty
            ? nil
            : try CodexImageDirectory(holding: invocation.attachments)
        
        defer { images?.remove() }
        
        guard let toolCalls = invocation.toolCalls, let hooks else {
            return try await run(
                invocation,
                configuration: native,
                agentArguments: agentArguments,
                images: images?.paths ?? []
            )
        }
        
        let terminator = SubprocessTerminator()
        let hook = CodexToolHook(toolCalls: toolCalls, terminator: terminator, onEvent: invocation.onEvent)
        let name = hooks.register { payload in await hook.answer(payload) }
        
        defer { hooks.remove(name) }
        
        let hookArguments = try await CodexHookInquiry(
            executable: executable,
            configuration: native,
            agentArguments: agentArguments
        )
        .arguments(running: hooks.command(of: name))
        
        return try await run(
            invocation,
            configuration: native,
            agentArguments: agentArguments + hookArguments,
            images: images?.paths ?? [],
            hook: hook,
            terminator: terminator
        )
    }
    
    // MARK: - Private
    /// One codex process over the session's thread, its tools between the hook
    /// where there is one.
    private func run(
        _ invocation: AgentInvocation,
        configuration native: CodexAgentConfiguration,
        agentArguments: [String],
        images: [String],
        hook: CodexToolHook? = nil,
        terminator: SubprocessTerminator? = nil
    ) async throws -> BackendResponse {
        let session = invocation.session as? CodexSession
        let baseIndex = session?.turnIndex ?? 0
        let resumed = session?.threadIdentifier
        let arguments = Self.arguments(agentArguments: agentArguments, images: images, resume: resumed)
        let modelLabel = invocation.agent.model?.displayName
        let eventLogContext = AgentEventLogContext.current
        let reader = CodexEventStream.Reader(tellsHookedCalls: hook == nil, onEvent: invocation.onEvent)
        let started = ContinuousClock.now
        let result: SubprocessResult
        
        do {
            result = try await Subprocess.run(
                executable: executable,
                arguments: arguments,
                cwd: native.workingDirectory,
                environment: native.environment,
                stdin: invocation.prompt,
                terminator: terminator,
                onStdoutLine: { frame, at in reader.feed(frame: frame, at: at) }
            )
        } catch {
            let toolEvents = reader.snapshot().toolEvents
            
            _ = await Self.logTools(
                hook?.finish(toolEvents) ?? toolEvents,
                invocation: invocation,
                model: modelLabel,
                turn: baseIndex,
                context: eventLogContext
            )
            
            throw error
        }
        
        let streamed = reader.snapshot()
        
        if let threadIdentifier = streamed.threadIdentifier {
            if session?.threadIdentifier != threadIdentifier { session?.rolloutPath = nil }
            
            session?.threadIdentifier = threadIdentifier
        }
        
        let parsed = streamed
        let observedToolEvents = await Self.logTools(
            hook?.finish(parsed.toolEvents) ?? parsed.toolEvents,
            invocation: invocation,
            model: modelLabel,
            turn: baseIndex,
            context: eventLogContext
        )
        
        try Task.checkCancellation()
        
        // The process ended for it, whatever it made of that.
        if let failure = await hook?.failure { throw failure }
        
        if result.exitCode != 0 {
            let detail = parsed.failure
                ?? Self.failureDetail(stderr: result.stderr, stdout: result.stdout)
            
            let exit = BackendNonzeroExit(
                "codex exit \(result.exitCode) (turn \(baseIndex)): \(detail)",
                exitCode: result.exitCode,
                stderr: result.stderr,
                stdout: result.stdout
            )
            
            if let resumed, result.stderr.contains(Self.missingThread) {
                throw BackendSessionLost(
                    "codex has no thread \(resumed) (turn \(baseIndex))",
                    exit: exit
                )
            }
            
            throw exit
        }
        
        try Self.validateSuccessfulProtocol(parsed)
        
        session?.turnIndex = baseIndex + 1
        
        let turnUsage = parsed.usage.map { total -> AgentUsage in
            let baseline = session?.cumulativeUsage
            session?.cumulativeUsage = total
            
            return baseline.map { baseline in total.subtracting(baseline) } ?? total
        }
        
        let rollout = CodexRollout(
            environment: ProcessInfo.processInfo.environment
                .merging(native.environment) { _, override in override }
        )
        
        // The sessions of every thread are searched once for the file.
        let file = session?.rolloutPath
            .map { path in URL(fileURLWithPath: path) }
            .flatMap { file in FileManager.default.fileExists(atPath: file.path) ? file : nil }
            ?? parsed.threadIdentifier.flatMap(rollout.file(of:))
        
        session?.rolloutPath = file?.path
        
        return BackendResponse(
            text: parsed.finalText,
            usage: turnUsage,
            toolEvents: observedToolEvents,
            stdoutLength: result.stdout.count,
            durationMs: (ContinuousClock.now - started).milliseconds,
            contextTokens: file.flatMap(rollout.contextTokens(in:))
        )
    }
    
    private static func logTools(
        _ completed: [ToolEvent],
        invocation: AgentInvocation,
        model: String?,
        turn: Int,
        context: AgentEventLogContext
    ) async -> [ToolEvent] {
        let observed = completed
            .enumerated()
            .sorted { left, right in
                let leftDate = left.element.startedAt ?? left.element.completedAt
                let rightDate = right.element.startedAt ?? right.element.completedAt
                
                switch (leftDate, rightDate) {
                case let (leftDate?, rightDate?) where leftDate != rightDate:
                    return leftDate < rightDate
                
                default:
                    return left.offset < right.offset
                }
            }
            .map(\.element)
        
        for (sequence, event) in observed.enumerated() {
            await AgentEventLog.tool(
                invocationID: invocation.id,
                model: model,
                turn: turn,
                sequence: sequence,
                name: event.name,
                input: event.input,
                result: event.result,
                isError: event.isError,
                durationMilliseconds: event.durationMs,
                startedAt: event.startedAt,
                completedAt: event.completedAt,
                context: context
            )
        }
        
        return observed
    }
}
