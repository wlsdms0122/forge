//
//  AntigravityBackend.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// Runs a turn as one process of `agy`. In a conversation opened with an agent
/// its `/compact` may reach the model as a prompt and compact nothing, so the
/// compacting is left to Forge.
struct AntigravityBackend: InstallationReportingBackend, QuotaProbingBackend {
    private struct UsagePayload: Decodable {
        struct Command: Decodable {
            struct PayloadData: Decodable {
                let groups: [Group]
            }
            
            let data: PayloadData?
        }
        
        struct Group: Decodable {
            let name: String?
            let buckets: [Bucket]
        }
        
        struct Bucket: Decodable {
            enum CodingKeys: String, CodingKey {
                case window
                case remainingFraction = "remaining_fraction"
                case resetTime = "reset_time"
            }
            
            let window: String
            let remainingFraction: Double?
            let resetTime: String?
        }
        
        let status: String?
        let error: String?
        let command: Command?
    }
    
    // MARK: - Property
    /// The options this backend writes itself, or that would take the prompt,
    /// the conversation or the output from where it reads and writes them.
    static let ownOptions: Set<String> = [
        "-p", "--print", "--prompt", "-i", "--prompt-interactive", "--model", "--effort", "--input-format",
        "--output-format", "-r", "--resume", "--conversation", "-c", "--continue", "--no-server", "--server"
    ]
    
    let executable: String
    let translator: AntigravityTranslator
    /// Where the tool hooks of a turn come back to.
    let hooks: BackendHookRelay
    
    // MARK: - Initializer
    init(
        executable: String = "agy",
        translator: AntigravityTranslator = AntigravityTranslator(),
        hooks: BackendHookRelay = BackendHookRelay()
    ) {
        self.executable = executable
        self.translator = translator
        self.hooks = hooks
    }
    
    // MARK: - Public
    static func arguments(
        configuration: AntigravityAgentConfiguration,
        folder: String?,
        resume conversationIdentifier: String?
    ) -> [String] {
        // A shared server would hold the turn past the process that is ended for it.
        var arguments = ["--input-format", "stream-json", "--output-format", "stream-json", "--no-server"]
        
        if let model = configuration.model { arguments += ["--model", model] }
        if let effort = configuration.effort { arguments += ["--effort", effort] }
        if let folder { arguments += ["--add-dir", folder] }
        if let conversationIdentifier { arguments += ["--conversation", conversationIdentifier] }
        
        return arguments + configuration.permissionArguments
    }
    
    /// The prompt on the one line `agy` reads it from.
    static func line(of prompt: String) throws -> String {
        let message: JSONValue = ["event": "user", "message": ["content": .string(prompt)]]
        
        return try message.text() + "\n"
    }
    
    static func validateSuccessfulProtocol(_ result: AntigravityStreamResult) throws {
        guard result.malformedLineCount == 0 else {
            throw BackendProtocolViolation("agy wrote \(result.malformedLineCount) line(s) that are no event")
        }
        
        guard result.conversationIdentifier?.isEmpty == false else {
            throw BackendProtocolViolation("agy ended a turn well and did not name its conversation")
        }
        
        guard result.sawResult else {
            throw BackendProtocolViolation("agy ended well without the result of its turn")
        }
    }
    
    func validate(_ agent: Agent) throws { _ = try translator.translate(agent) }
    
    func validate(_ attachments: [Attachment]) throws { try BackendKind.antigravity.validate(attachments) }
    
    func canContinue(_ session: any BackendSession, with agent: Agent) throws -> Bool {
        let configuration = try translator.translate(agent)
        
        guard
            let session = session as? AntigravitySession,
            session.conversationIdentifier != nil
        else {
            return true
        }
        
        return session.agentName == configuration.agentName
    }
    
    func openSession() -> any BackendSession { AntigravitySession() }
    
    func probeInstallation(timeout: Duration) async throws -> BackendInstallation {
        try await ProviderProbe.probeVersion(executable: executable, timeout: timeout)
    }
    
    func probeQuota(timeout: Duration) async throws -> QuotaSnapshot {
        let result = try await ProviderProbe.run(
            executable: executable,
            arguments: ["usage", "--json"],
            timeout: timeout
        )
        
        if result.exitCode != 0 {
            let payloadError = (try? JSONDecoder().decode(UsagePayload.self, from: result.stdoutData))?.error
            
            throw ProviderProbeError(
                code: .failed,
                message: ProviderProbe.message(result.stderr, payloadError, fallback: "exit \(result.exitCode)")
            )
        }
        
        guard let payload = try? JSONDecoder().decode(UsagePayload.self, from: result.stdoutData) else {
            throw ProviderProbeError(code: .unreadable, message: "agy usage output is not readable")
        }
        
        if let status = payload.status, status.uppercased() != "SUCCESS" {
            throw ProviderProbeError(
                code: .failed,
                message: ProviderProbe.message(payload.error, fallback: "agy usage status \(status)")
            )
        }
        
        guard let rawGroups = payload.command?.data?.groups else {
            throw ProviderProbeError(code: .unreadable, message: "agy usage output is missing quota groups")
        }
        
        let observedAt = Date()
        var groups: [QuotaGroup] = []
        
        for rawGroup in rawGroups {
            let groupName = rawGroup.name
                .map { text in text.trimmingCharacters(in: .whitespacesAndNewlines) }
                .flatMap { text in text.isEmpty ? nil : text }
            var windows: [QuotaWindowEntry] = []
            
            for bucket in rawGroup.buckets {
                let normalizedWindow = QuotaWindow.normalize(bucket.window)
                
                guard !normalizedWindow.isEmpty else {
                    throw ProviderProbeError(code: .unreadable, message: "agy usage bucket has an empty window")
                }
                
                let remaining = bucket.remainingFraction.map { value in min(max(value, 0.0), 1.0) }
                let resetsAt = bucket.resetTime.flatMap { text in text.isEmpty ? nil : ISO8601.parse(text) }
                
                windows.append(
                    QuotaWindowEntry(
                        window: normalizedWindow,
                        remaining: remaining,
                        resetsAt: resetsAt,
                        observedAt: observedAt
                    )
                )
            }
            
            windows.sort { left, right in QuotaWindow.isShorter(left.window, right.window) }
            groups.append(QuotaGroup(name: groupName, windows: windows))
        }
        
        return QuotaSnapshot(observedAt: observedAt, groups: groups)
    }
    
    func record(of session: any BackendSession) throws -> JSONValue {
        guard let session = session as? AntigravitySession else {
            throw BackendSessionNotKept("the session is not one agy opened")
        }
        
        return try JSONValue(
            encoding: AntigravitySessionRecord(
                conversationIdentifier: session.conversationIdentifier,
                agentName: session.agentName,
                turnIndex: session.turnIndex,
                folderName: session.folderName
            )
        )
    }
    
    func session(from record: JSONValue) throws -> any BackendSession {
        guard
            case let .object(fields) = record,
            fields["session_id"] == nil,
            fields["thread_id"] == nil,
            fields["messages"] == nil,
            let decoded: AntigravitySessionRecord = try? record.decoded(),
            decoded.turnIndex == 0 || decoded.conversationIdentifier != nil
        else {
            throw BackendSessionNotKept("the record does not name an agy session")
        }
        
        return AntigravitySession(
            conversationIdentifier: decoded.conversationIdentifier,
            agentName: decoded.agentName,
            turnIndex: decoded.turnIndex,
            folderName: decoded.folderName ?? UUID().uuidString
        )
    }
    
    func invoke(_ invocation: AgentInvocation) async throws -> BackendResponse {
        let configuration = try translator.translate(invocation.agent)
        let session = invocation.session as? AntigravitySession
        let agent = configuration.agentName.flatMap(AntigravityAgent.init)
        let folderName = session?.folderName ?? UUID().uuidString
        
        try Self.validate(configuration, in: session)
        try Task.checkCancellation()
        
        guard let toolCalls = invocation.toolCalls else {
            let directory = try agent.map { agent in try AntigravityDirectory(name: folderName, agent: agent) }
            
            defer { directory?.remove() }
            
            return try await run(invocation, configuration: configuration, folder: directory?.path)
        }
        
        let terminator = SubprocessTerminator()
        let hook = AntigravityToolHook(toolCalls: toolCalls, terminator: terminator, onEvent: invocation.onEvent)
        let name = hooks.register { payload in await hook.answer(payload) }
        
        defer { hooks.remove(name) }
        
        let directory = try AntigravityDirectory(
            name: folderName,
            agent: agent,
            hooks: AntigravityToolHook.declaration(running: hooks.command(of: name))
        )
        
        defer { directory.remove() }
        
        if session?.hasConfirmedHooks != true {
            try await AntigravityHookInquiry(
                executable: executable,
                configuration: configuration,
                folder: directory.path
            )
            .confirm(name)
            
            session?.hasConfirmedHooks = true
        }
        
        return try await run(
            invocation,
            configuration: configuration,
            folder: directory.path,
            hook: hook,
            terminator: terminator
        )
    }
    
    // MARK: - Private
    /// One agy process over the session's conversation, its tools between the
    /// hook where there is one.
    private func run(
        _ invocation: AgentInvocation,
        configuration: AntigravityAgentConfiguration,
        folder: String?,
        hook: AntigravityToolHook? = nil,
        terminator: SubprocessTerminator? = nil
    ) async throws -> BackendResponse {
        let session = invocation.session as? AntigravitySession
        let turn = session?.turnIndex ?? 0
        let resumed = session?.conversationIdentifier
        let reader = AntigravityStreamReader(tellsCalls: hook == nil, onEvent: invocation.onEvent)
        let started = ContinuousClock.now
        let output: SubprocessResult
        
        do {
            output = try await Subprocess.run(
                executable: executable,
                arguments: Self.arguments(configuration: configuration, folder: folder, resume: resumed),
                cwd: configuration.workingDirectory,
                environment: configuration.environment,
                stdin: Self.line(of: invocation.prompt),
                terminator: terminator,
                onStdoutLine: { frame, at in reader.feed(frame: frame, at: at) }
            )
        } catch {
            let toolEvents = reader.snapshot().toolEvents
            
            await log(hook?.finish(toolEvents) ?? toolEvents, of: invocation, turn: turn)
            
            throw error
        }
        
        let result = reader.snapshot()
        let toolEvents = await hook?.finish(result.toolEvents) ?? result.toolEvents
        
        await log(toolEvents, of: invocation, turn: turn)
        
        if let conversationIdentifier = result.conversationIdentifier, !conversationIdentifier.isEmpty {
            session?.conversationIdentifier = conversationIdentifier
            session?.agentName = configuration.agentName
        }
        
        try Task.checkCancellation()
        
        // The process ended for it, whatever it made of that.
        if let failure = await hook?.failure { throw failure }
        
        guard output.exitCode == 0, result.failure == nil else {
            throw Self.failure(of: result, output: output, turn: turn, resumed: resumed)
        }
        
        try Self.validateSuccessfulProtocol(result)
        
        session?.turnIndex = turn + 1
        
        return BackendResponse(
            text: result.finalText,
            usage: result.usage,
            toolEvents: toolEvents,
            stdoutLength: output.stdout.count,
            durationMs: (ContinuousClock.now - started).milliseconds,
            contextTokens: result.contextTokens,
            isCompacted: result.sawCompaction
        )
    }
    
    /// A conversation keeps the tools of the agent it was opened with. Gone on
    /// with under another, it would hold the tools the permission leaves out,
    /// while `agy` names the other as its agent.
    private static func validate(
        _ configuration: AntigravityAgentConfiguration,
        in session: AntigravitySession?
    ) throws {
        guard
            let session, session.conversationIdentifier != nil,
            session.agentName != configuration.agentName
        else {
            return
        }
        
        let name = { (agent: String?) in agent.map { agent in "the agent '\(agent)'" } ?? "agy's own agent" }
        
        throw AgentValidationError(
            "invoke: the session's conversation was opened with \(name(session.agentName)), and the permission now"
                + " names \(name(configuration.agentName)); agy keeps the tools of the first, so the permission"
                + " needs a new session"
        )
    }
    
    private static func failure(
        of result: AntigravityStreamResult,
        output: SubprocessResult,
        turn: Int,
        resumed: String?
    ) -> any Error {
        let detail = result.failure
            ?? [output.stderr.trimmingCharacters(in: .whitespacesAndNewlines), Diagnostics.lastLine(output.stdout)]
                .first { text in !text.isEmpty }
            ?? ""
        let exit = BackendNonzeroExit(
            "agy exit \(output.exitCode) (turn \(turn)): \(detail.prefix(300))",
            exitCode: output.exitCode,
            stderr: output.stderr,
            stdout: output.stdout
        )
        
        guard let resumed, result.failure == "conversation \"\(resumed)\" not found" else { return exit }
        
        return BackendSessionLost("agy has no conversation \(resumed) (turn \(turn))", exit: exit)
    }
    
    private func log(_ toolEvents: [ToolEvent], of invocation: AgentInvocation, turn: Int) async {
        for (sequence, event) in toolEvents.enumerated() {
            await AgentEventLog.tool(
                invocationID: invocation.id,
                model: invocation.agent.model?.displayName,
                turn: turn,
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
    }
}
