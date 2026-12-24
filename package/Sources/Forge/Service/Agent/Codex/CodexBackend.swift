//
//  CodexBackend.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

struct CodexBackend: Backend {
    // MARK: - Property
    // The options, and the tables of codex's config, this backend writes itself.
    private static let ownOptions: Set<String> = ["--model", "--json"]
    private static let ownTables: Set<Substring> = ["hooks", "shell_environment_policy"]
    // What codex says of a resume whose thread it has no record of.
    private static let missingThread = "no rollout found for thread id"
    
    let executable: String
    let translator: CodexTranslator
    
    // MARK: - Initializer
    init(executable: String = "codex", translator: CodexTranslator = CodexTranslator()) {
        self.executable = executable
        self.translator = translator
    }
    
    // MARK: - Public
    // The option or the config key an argument spells, where this backend writes it itself.
    static func ownOption(_ argument: String) -> String? {
        if ownOptions.contains(argument) { return argument }

        // A config override is `<key>=<value>`, its key a path of tables.
        guard
            let key = argument.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).first,
            key.count < argument.count,
            let table = key.split(separator: ".").first,
            ownTables.contains(table)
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
    
    static func arguments(agentArguments: [String], resume threadIdentifier: String?) -> [String] {
        var arguments = ["exec"]
        
        if threadIdentifier != nil { arguments.append("resume") }
        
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
    
    func openSession() -> any BackendSession { CodexSession() }
    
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
        guard let record: CodexSessionRecord = try? record.decoded() else {
            throw BackendSessionNotKept("the record does not name a codex session")
        }
        
        return CodexSession(
            threadIdentifier: record.threadIdentifier,
            turnIndex: record.turnIndex,
            cumulativeUsage: record.usage,
            rolloutPath: record.rolloutPath
        )
    }
    
    func invoke(_ invocation: AgentInvocation) async throws -> BackendResponse {
        let translated = try translator.translate(invocation.agent)
        let native = translated.value
        
        await AgentEventLog.translation(
            invocationID: invocation.id,
            backend: "codex",
            diagnostics: translated.diagnostics
        )
        
        let session = invocation.session as? CodexSession
        let baseIndex = session?.turnIndex ?? 0
        // The turn that writes a summary is the wait a compaction costs.
        let agentArguments = translator.agentArguments(configuration: native)
            + (invocation.isSummaryRequest ? ["-c", "model_reasoning_effort=\"low\""] : [])
        let resumed = session?.threadIdentifier
        let arguments = Self.arguments(agentArguments: agentArguments, resume: resumed)
        let modelLabel = invocation.agent.model?.displayName
        let eventLogContext = AgentEventLogContext.current
        let reader = CodexEventStream.Reader()
        let started = ContinuousClock.now
        
        try Task.checkCancellation()
        
        let result: SubprocessResult
        
        do {
            result = try await Subprocess.run(
                executable: executable,
                args: arguments,
                cwd: native.workingDirectory,
                envExtra: native.environment,
                stdin: invocation.prompt,
                onStdoutLine: { frame, at in reader.feed(frame: frame, at: at) }
            )
        } catch {
            _ = await Self.logTools(
                reader.snapshot().toolEvents,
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
            parsed.toolEvents,
            invocation: invocation,
            model: modelLabel,
            turn: baseIndex,
            context: eventLogContext
        )
        
        try Task.checkCancellation()
        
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
    
    // MARK: - Private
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
