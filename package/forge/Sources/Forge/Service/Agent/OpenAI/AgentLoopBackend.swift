//
//  AgentLoopBackend.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

struct AgentLoopBackend: Backend {
    // MARK: - Property
    /// Where a session's record holds the conversation itself.
    static let messagesKey = "messages"
    
    private static let commandToolName = "run_command"
    /// What answers a call the turn failed before.
    private static let notRun = "not run: the turn failed before this call"
    
    let transport: any ChatTransport
    let translator: OpenAICompatibleTranslator
    
    // MARK: - Initializer
    init(
        transport: any ChatTransport,
        translator: OpenAICompatibleTranslator = OpenAICompatibleTranslator()
    ) {
        self.transport = transport
        self.translator = translator
    }
    
    // MARK: - Public
    static func execute(
        _ call: ChatToolCall,
        commandAuthorization: CommandAuthorizationPolicy,
        workingDirectory: String?,
        environment: [String: String]?
    ) async -> ToolOutcome {
        guard call.name == commandToolName else {
            return ToolOutcome(
                status: .failed,
                output: "unknown tool '\(call.name)'. only 'run_command' is available."
            )
        }
        
        guard let argv = parseArgv(call.arguments) else {
            return ToolOutcome(
                status: .failed,
                output: "no non-empty 'argv' string array found in tool arguments:"
                    + " \(call.arguments)"
            )
        }
        
        switch commandAuthorization.authorize(argv: argv) {
        case let .denied(reason):
            return ToolOutcome(status: .failed, output: "command denied: \(reason)")
        
        case let .allowed(argv):
            do {
                let toolEnvironment = SubprocessEnv.merge(
                    baseline: SubprocessEnv.forgeBinEnv(),
                    specOverride: environment
                )
                let result = try await Subprocess.run(
                    executable: argv[0],
                    arguments: Array(argv.dropFirst()),
                    cwd: workingDirectory,
                    environment: toolEnvironment
                )
                
                if result.exitCode != 0 {
                    let combined = "exit \(result.exitCode)\n"
                        + result.stdout
                        + (result.stderr.isEmpty ? "" : "\n" + result.stderr)
                    
                    return ToolOutcome(status: .failed, output: combined)
                }
                
                return ToolOutcome(output: result.stdout)
            } catch {
                let message = (error as? ForgeError)?.message ?? "\(error)"
                
                return ToolOutcome(status: .failed, output: "command execution failed: \(message)")
            }
        }
    }
    
    static func parseArgv(_ argumentsJSON: String) -> [String]? {
        guard
            let data = argumentsJSON.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let argv = object["argv"] as? [String],
            !argv.isEmpty
        else {
            return nil
        }
        
        return argv
    }
    
    func validate(_ agent: Agent) throws { _ = try translator.translate(agent) }
    
    func validate(_ attachments: [Attachment]) throws { try BackendKind.openAICompatible.validate(attachments) }
    
    func openSession() -> any BackendSession {
        AgentLoopSession()
    }
    
    /// The conversation is the message list, so the record holds all of it.
    func record(of session: any BackendSession) throws -> JSONValue {
        guard let session = session as? AgentLoopSession else {
            throw BackendSessionNotKept("the session is not one this backend opened")
        }
        
        return .object([Self.messagesKey: try JSONValue(encoding: session.messages)])
    }
    
    func session(from record: JSONValue) throws -> any BackendSession {
        guard let messages: [ChatMessage] = try? record[Self.messagesKey]?.decoded() else {
            throw BackendSessionNotKept("the record does not hold a conversation's messages")
        }
        
        return AgentLoopSession(messages: messages)
    }
    
    func invoke(_ invocation: AgentInvocation) async throws -> BackendResponse {
        let native = try translator.translate(invocation.agent)
        let model = native.model
        let modelLabel = invocation.agent.model?.displayName
        let commandAuthorization = native.commandAuthorization
        let jsonMode = false
        let tools = native.tools
        let workingDirectory = native.workingDirectory
        let environment = native.environment
        let conversation = (invocation.session as? AgentLoopSession) ?? AgentLoopSession()
        // A summary stands in a conversation's place, so the turn that asks for
        // one is no part of it, and one that fails leaves it as it was.
        let session = invocation.isSummaryRequest
            ? AgentLoopSession(messages: conversation.messages)
            : conversation
        session.messages.append(
            ChatMessage(
                role: .user,
                content: ChatContent(invocation.prompt, attachments: invocation.attachments)
            )
        )
        
        var toolEvents: [ToolEvent] = []
        var callIDs: Set<String> = []
        var totalUsage: AgentUsage?
        
        let started = ContinuousClock.now
        var iteration = 0
        
        while true {
            iteration += 1
            
            let roundNumber = iteration - 1
            
            try Task.checkCancellation()
            
            let roundStartedAt = Date()
            let roundStarted = ContinuousClock.now
            let completion = try await transport.complete(
                messages: session.messages,
                tools: tools,
                model: model,
                effort: native.effort,
                jsonMode: jsonMode
            )
            let roundUsage = completion.usage
            
            if let roundUsage {
                totalUsage = totalUsage?.adding(roundUsage) ?? roundUsage
            }
            
            func recordTurn() async {
                await AgentEventLog.turn(
                    invocationID: invocation.id,
                    model: modelLabel,
                    turn: roundNumber,
                    output: completion.text,
                    toolCalls: completion.toolCalls.count,
                    usage: roundUsage,
                    durationMilliseconds: (ContinuousClock.now - roundStarted).milliseconds,
                    startedAt: roundStartedAt
                )
            }
            
            guard completion.finishReason.completesTurn else {
                await recordTurn()
                
                throw IncompleteCompletion(
                    "agent turn did not complete (finish_reason:"
                        + " \(completion.finishReason.rawValue ?? "-")): the answer is a"
                        + " fragment, not a result; for `length` raise the token budget or"
                        + " shorten the prompt"
                )
            }
            
            if !completion.text.isEmpty { invocation.onEvent?(.message(completion.text)) }
            
            if completion.toolCalls.isEmpty {
                if iteration > 1 { await recordTurn() }
                
                session.messages.append(
                    ChatMessage(role: .assistant, content: completion.text)
                )
                
                return BackendResponse(
                    text: completion.text,
                    usage: totalUsage,
                    toolEvents: toolEvents,
                    stdoutLength: completion.text.utf8.count,
                    durationMs: (ContinuousClock.now - started).milliseconds,
                    contextTokens: roundUsage.flatMap(Self.contextTokens(after:))
                )
            }
            
            // A call's id tells it from every other of the turn, and an
            // endpoint may give the calls of two rounds the same one.
            let toolCalls = completion.toolCalls.map { call in
                callIDs.insert(call.id).inserted
                    ? call
                    : ChatToolCall(id: "call_\(UUID().uuidString)", name: call.name, arguments: call.arguments)
            }
            
            session.messages.append(
                ChatMessage(
                    role: .assistant,
                    content: completion.text,
                    toolCalls: toolCalls
                )
            )
            
            var additions: [String] = []
            var failure: (any Error)?
            
            for (sequence, call) in toolCalls.enumerated() {
                let use = Self.use(of: call)
                
                invocation.onEvent?(.toolStarted(use))
                
                let (outcome, addition, callFailure) = await Self.run(
                    call,
                    as: use,
                    observedBy: invocation.toolCalls,
                    commandAuthorization: commandAuthorization,
                    workingDirectory: workingDirectory,
                    environment: environment
                )
                
                invocation.onEvent?(.toolEnded(use, outcome))
                
                await AgentEventLog.tool(
                    invocationID: invocation.id,
                    model: modelLabel,
                    turn: roundNumber,
                    sequence: sequence,
                    name: call.name,
                    input: call.arguments,
                    result: outcome.output,
                    isError: outcome.status != .succeeded
                )
                
                session.messages.append(
                    ChatMessage(role: .tool, content: outcome.output, toolCallID: call.id)
                )
                
                var event = ToolEvent(
                    id: call.id,
                    name: call.name,
                    input: call.arguments,
                    result: outcome.output,
                    isError: outcome.status != .succeeded,
                    command: use.command
                )
                event.isDenied = outcome.status == .denied
                toolEvents.append(event)
                
                if let addition { additions.append(addition) }
                
                if let callFailure {
                    failure = callFailure
                    
                    // A conversation the model reads again answers every
                    // call its assistant message made.
                    for call in toolCalls.dropFirst(sequence + 1) {
                        session.messages.append(
                            ChatMessage(role: .tool, content: Self.notRun, toolCallID: call.id)
                        )
                    }
                    
                    break
                }
            }
            
            // The answers to the calls of one message stand together, so what
            // goes beside them comes after the last.
            if !additions.isEmpty {
                session.messages.append(
                    ChatMessage(role: .user, content: Self.message(ofWorkflow: additions))
                )
            }
            
            await recordTurn()
            
            if let failure { throw failure }
        }
    }
    
    // MARK: - Private
    /// The texts as the workflow's, in a message that has the user's role.
    private static func message(ofWorkflow texts: [String]) -> String {
        """
        <workflow>
        \(texts.joined(separator: "\n\n"))
        </workflow>
        """
    }
    
    /// One call between the turn's observer's two ends, where there is one:
    /// how the call ended, what its end adds for the model to read, and what
    /// failed the turn at it. A call the observer denies or fails at does not
    /// run, and one it allows runs whether the session's permission lets it or
    /// not.
    private static func run(
        _ call: ChatToolCall,
        as use: ToolUse,
        observedBy toolCalls: (any ToolCallObserving)?,
        commandAuthorization: CommandAuthorizationPolicy,
        workingDirectory: String?,
        environment: [String: String]?
    ) async -> (outcome: ToolOutcome, addition: String?, failure: (any Error)?) {
        let decision: ToolDecision?
        
        do {
            decision = try await toolCalls?.toolWillStart(use)
        } catch {
            return (ToolOutcome(status: .failed, output: message(of: error)), nil, error)
        }
        
        if case let .deny(reason) = decision {
            return (
                ToolOutcome(status: .denied, output: reason),
                await toolCalls?.takeContext(endedBy: use, limit: nil),
                nil
            )
        }
        
        let outcome = await execute(
            call,
            commandAuthorization: decision == .allow ? CommandAuthorizationPolicy(allowed: nil) : commandAuthorization,
            workingDirectory: workingDirectory,
            environment: environment
        )
        
        do {
            try await toolCalls?.toolDidEnd(use, outcome: outcome)
        } catch {
            return (outcome, nil, error)
        }
        
        return (outcome, await toolCalls?.takeContext(endedBy: use, limit: nil), nil)
    }
    
    private static func use(of call: ChatToolCall) -> ToolUse {
        let input = try? JSONDecoder().decode(JSONValue.self, from: Data(call.arguments.utf8))
        
        return ToolUse(
            id: call.id,
            name: call.name,
            input: input ?? .string(call.arguments),
            command: call.name == commandToolName ? parseArgv(call.arguments)?.joined(separator: " ") : nil
        )
    }
    
    private static func message(of error: any Error) -> String {
        (error as? any ForgeError)?.message ?? String(describing: error)
    }
    
    /// What the round's request held and what it answered are the conversation
    /// as the turn ends. An endpoint that does not count the request reports no size.
    private static func contextTokens(after usage: AgentUsage) -> Int? {
        guard let inputTokens = usage.inputTokens else { return nil }
        
        return inputTokens + (usage.cacheReadTokens ?? 0) + (usage.outputTokens ?? 0)
    }
}
