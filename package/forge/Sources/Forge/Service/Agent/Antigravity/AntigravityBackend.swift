//
//  AntigravityBackend.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

struct AntigravityBackend: CompactingBackend {
    // MARK: - Property
    /// The options this backend writes itself, or that would take the prompt,
    /// the conversation or the output from where it reads and writes them.
    static let ownOptions: Set<String> = [
        "-p", "--print", "--prompt", "-i", "--prompt-interactive", "--model", "--input-format", "--output-format",
        "-r", "--resume", "--conversation", "-c", "--continue", "--no-server", "--server"
    ]
    
    let executable: String
    let translator: AntigravityTranslator
    
    // MARK: - Initializer
    init(executable: String = "agy", translator: AntigravityTranslator = AntigravityTranslator()) {
        self.executable = executable
        self.translator = translator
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
        if let folder { arguments += ["--add-dir", folder] }
        if let conversationIdentifier { arguments += ["--conversation", conversationIdentifier] }
        
        // A conversation keeps the agent it was opened with. Where one is named
        // `agy` hands `/compact` to the model and compacts nothing.
        return arguments + (
            conversationIdentifier == nil ? configuration.permissionArguments : configuration.agentlessArguments
        )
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
    
    func openSession() -> any BackendSession { AntigravitySession() }
    
    func record(of session: any BackendSession) throws -> JSONValue {
        guard let session = session as? AntigravitySession else {
            throw BackendSessionNotKept("the session is not one agy opened")
        }
        
        return try JSONValue(
            encoding: AntigravitySessionRecord(
                conversationIdentifier: session.conversationIdentifier,
                agentName: session.agentName,
                turnIndex: session.turnIndex
            )
        )
    }
    
    func session(from record: JSONValue) throws -> any BackendSession {
        guard let record: AntigravitySessionRecord = try? record.decoded() else {
            throw BackendSessionNotKept("the record does not name an agy session")
        }
        
        return AntigravitySession(
            conversationIdentifier: record.conversationIdentifier,
            agentName: record.agentName,
            turnIndex: record.turnIndex
        )
    }
    
    func invoke(_ invocation: AgentInvocation) async throws -> BackendResponse {
        let configuration = try translator.translate(invocation.agent)
        
        guard invocation.toolCalls == nil else {
            throw BackendHookUnsupported("agy is not made to call a tool handler")
        }
        
        let session = invocation.session as? AntigravitySession
        
        try Self.validate(configuration, in: session)
        try Task.checkCancellation()
        
        let turn = session?.turnIndex ?? 0
        let resumed = session?.conversationIdentifier
        let agent = resumed == nil ? configuration.agentName.flatMap(AntigravityAgent.init) : nil
        let directory = try agent.map { agent in try AntigravityDirectory(agents: [agent]) }
        
        defer { directory?.remove() }
        
        let reader = AntigravityStreamReader(onEvent: invocation.onEvent)
        let started = ContinuousClock.now
        let output = try await Subprocess.run(
            executable: executable,
            arguments: Self.arguments(configuration: configuration, folder: directory?.path, resume: resumed),
            cwd: configuration.workingDirectory,
            environment: configuration.environment,
            stdin: Self.line(of: invocation.prompt),
            onStdoutLine: { frame, at in reader.feed(frame: frame, at: at) }
        )
        let result = reader.snapshot()
        
        await log(result.toolEvents, of: invocation, turn: turn)
        
        if let conversationIdentifier = result.conversationIdentifier, !conversationIdentifier.isEmpty {
            session?.conversationIdentifier = conversationIdentifier
            session?.agentName = configuration.agentName
        }
        
        try Task.checkCancellation()
        
        guard output.exitCode == 0, result.failure == nil else {
            throw Self.failure(of: result, output: output, turn: turn, resumed: resumed)
        }
        
        try Self.validateSuccessfulProtocol(result)
        
        session?.turnIndex = turn + 1
        
        return BackendResponse(
            text: result.finalText,
            usage: result.usage,
            toolEvents: result.toolEvents,
            stdoutLength: output.stdout.count,
            durationMs: (ContinuousClock.now - started).milliseconds,
            contextTokens: result.contextTokens,
            isCompacted: result.sawCompaction
        )
    }
    
    func compact(
        _ session: any BackendSession,
        turn: @Sendable (String) async throws -> BackendResponse
    ) async throws -> BackendResponse {
        try await turn("/compact")
    }
    
    // MARK: - Private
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
