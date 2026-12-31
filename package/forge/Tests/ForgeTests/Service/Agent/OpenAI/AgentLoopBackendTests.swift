//
//  AgentLoopBackendTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("AgentLoopBackend Tests")
struct AgentLoopBackendTests {
    private actor FailOnceChatTransport: ChatTransport {
        private var failed = false
        private(set) var lastMessages: [ChatMessage] = []
        func complete(
            messages: [ChatMessage],
            tools: [ToolSpec],
            model: String?,
            effort: String?,
            jsonMode: Bool
        ) async throws -> ChatCompletion {
            lastMessages = messages
            if !failed {
                failed = true
                throw BackendUnavailable("transient")
            }
            
            return ChatCompletion(text: "recovered")
        }
    }
    
    private actor FailAfterToolRoundTransport: ChatTransport {
        private var call = 0
        private let first: ChatCompletion
        private(set) var lastMessages: [ChatMessage] = []
        init(first: ChatCompletion) { self.first = first }
        func complete(
            messages: [ChatMessage],
            tools: [ToolSpec],
            model: String?,
            effort: String?,
            jsonMode: Bool
        ) async throws -> ChatCompletion {
            call += 1
            lastMessages = messages
            switch call {
            case 1: return first
            case 2: throw BackendUnavailable("mid-loop transient")
            default: return ChatCompletion(text: "recovered")
            }
        }
    }
    
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("with no tools, completes in a single round trip")
    func singleShotWhenNoTools() async throws {
        // Given
        let transport = StubChatTransport([ChatCompletion(text: "hello")])
        let backend = Self.backend(transport)
        
        // When
        let result = try await backend.invoke(invocation(agent()))
        let callCount = await transport.callCount
        
        // Then
        #expect(result.text == "hello")
        #expect(callCount == 1)
        #expect(result.toolEvents.isEmpty)
    }
    
    @Test("the session accumulates consecutive user turns")
    func sessionAccumulatesConsecutiveUserTurns() async throws {
        // Given
        let transport = StubChatTransport([
            ChatCompletion(text: "boot-ack"),
            ChatCompletion(text: "ok")
        ])
        let backend = Self.backend(transport)
        let agent = agent()
        let session = backend.openSession()
        
        // When
        _ = try await backend.invoke(AgentInvocation(id: "t0", agent: agent, prompt: "turn-zero", session: session))
        _ = try await backend.invoke(AgentInvocation(id: "t1", agent: agent, prompt: "turn-one", session: session))
        let users = await transport.lastMessages.filter { message in message.role == .user }.map { message in message.content.plainText }
        
        // Then
        #expect(users == ["turn-zero", "turn-one"], "the session accumulates consecutive agent turns as user messages")
    }
    
    @Test("a sent user message stays in the session even when the turn fails")
    func failedTurnStillWritesUserMessageBackToSession() async throws {
        // Given
        let transport = FailOnceChatTransport()
        let backend = Self.backend(transport)
        let agent = agent()
        let session = backend.openSession()
        do {
            _ = try await backend.invoke(
                AgentInvocation(id: "failed", agent: agent, prompt: "first", session: session))
            
        // When
            
            // Then
            Issue.record("first transport call must fail")
        } catch is BackendUnavailable {}
        _ = try await backend.invoke(
            AgentInvocation(id: "retry", agent: agent, prompt: "second", session: session))
        let users = await transport.lastMessages
        .filter { message in message.role == .user }.map { message in message.content.plainText }
        #expect(users == ["first", "second"])
    }
    
    @Test("records of already-executed tools survive even when the send after tool execution fails")
    func transportFailureAfterToolRoundKeepsExecutedToolsInSession() async throws {
        // Given
        let transport = FailAfterToolRoundTransport(
            first: commandCall("echo kept-evidence"))
        let backend = Self.backend(transport)
        let agent = agent("echo")
        let session = backend.openSession()
        do {
            _ = try await backend.invoke(
                AgentInvocation(id: "die-mid", agent: agent, prompt: "first", session: session))
            
        // When
            
            // Then
            Issue.record("the second transport call should fail")
        } catch is BackendUnavailable {}
        _ = try? await backend.invoke(
            AgentInvocation(id: "retry", agent: agent, prompt: "second", session: session))
        let seen = await transport.lastMessages
        #expect(seen.contains { message in message.role == .tool && message.content.plainText?.contains("kept-evidence") == true }, "if executed tool results vanish from the session, the next turn's model is unaware of its own bash side effects")
        #expect(seen.contains { message in message.role == .assistant && !(message.toolCalls ?? []).isEmpty }, "the assistant tool_calls turn must be preserved too")
    }
    
    @Test("runs the tool and produces the final answer from its result")
    func runsToolThenReturnsFinal() async throws {
        // Given
        let transport = StubChatTransport([
            commandCall("echo loop-marker-xyz"),
            ChatCompletion(text: "done")
        ])
        let backend = Self.backend(transport)
        
        // When
        let result = try await backend.invoke(invocation(agent("echo")))
        let callCount = await transport.callCount
        let lastMessages = await transport.lastMessages
        
        // Then
        #expect(result.text == "done")
        #expect(callCount == 2)
        #expect(result.toolEvents.count == 1)
        #expect(result.toolEvents.first?.name == "run_command")
        #expect(!(result.toolEvents.first?.isError ?? true))
        #expect(result.toolEvents.first?.result.contains("loop-marker-xyz") ?? false, "tool stdout must be carried in the event")
        let toolMessage = lastMessages.first { lastMessage in lastMessage.role == .tool }
        #expect(toolMessage != nil)
        #expect(toolMessage?.content.plainText?.contains("loop-marker-xyz") ?? false)
    }
    
    @Test("a permission of every command runs whatever the model asks")
    func permissionOfEveryCommandRunsAny() async throws {
        // Given
        let transport = StubChatTransport([
            commandCall("echo bypass-marker-abc"),
            ChatCompletion(text: "done")
        ])
        let backend = Self.backend(transport)
        let agent = agent("every")
        
        // When
        let result = try await backend.invoke(invocation(agent))
        
        // Then
        #expect(result.text == "done")
        #expect(result.toolEvents.count == 1)
        #expect(!(result.toolEvents.first?.isError ?? true))
        #expect(result.toolEvents.first?.result.contains("bypass-marker-abc") ?? false)
    }
    
    @Test("a provider-only model reaches the transport with no model")
    func providerOnlyModelReachesTransportWithNoModel() async throws {
        // Given
        let transport = StubChatTransport([ChatCompletion(text: "ok")])
        let sut = Self.backend(transport)
        let agent = try Agent(model: "local")
        
        // When
        let response = try await sut.invoke(invocation(agent))
        
        // Then
        let callCount = await transport.callCount
        let lastModel = await transport.lastModel
        
        #expect(response.text == "ok")
        #expect(callCount == 1)
        #expect(lastModel == nil)
    }
    
    @Test("denied commands are fed back to the model as errors")
    func deniedCommandFedBackAsError() async throws {
        // Given
        let transport = StubChatTransport([
            commandCall("rm -rf /tmp/should-not-run"),
            ChatCompletion(text: "ok")
        ])
        let backend = Self.backend(transport)
        
        // When
        let result = try await backend.invoke(invocation(agent("echo")))
        
        // Then
        #expect(result.text == "ok")
        #expect(result.toolEvents.count == 1)
        #expect(result.toolEvents.first?.isError ?? false)
        #expect(result.toolEvents.first?.result.contains("denied") ?? false)
    }
    
    @Test("unknown tool calls are also fed back as errors")
    func unknownToolFedBackAsError() async throws {
        // Given
        let transport = StubChatTransport([
            ChatCompletion(
                text: "",
                toolCalls: [ChatToolCall(id: "c1", name: "python",
                        arguments: "{}")],
                finishReason: .toolCalls),
            ChatCompletion(text: "ok")
        ])
        let backend = Self.backend(transport)
        
        // When
        let result = try await backend.invoke(invocation(agent("echo")))
        
        // Then
        #expect(result.text == "ok")
        #expect(result.toolEvents.first?.isError ?? false)
    }
    
    @Test(
        "the tool loop runs to completion against a real Ollama",
        .enabled(
            if: ProcessInfo.processInfo.environment["FORGE_LIVE_OLLAMA"] == "1",
            "live test, runs only when FORGE_LIVE_OLLAMA=1 (requires Ollama)"
        )
    )
    func liveOllamaAgentLoop() async throws {
        // Given
        let transport = OpenAICompatibleTransport(
            baseURL: URL(string: "http://localhost:11434/v1")!)
        let backend = Self.backend(transport)
        let agent = try Agent(
            model: "local:llama3.1:8b",
            permission: "echo")
        let invocation = AgentInvocation(
            id: "live", agent: agent,
            prompt: "You run executables via the run_command tool. "
            + "Its only argument is a JSON string array field named 'argv'.\n\n"
            + "Use run_command with argv [\"echo\",\"loop-marker-live\"].")
        
        // When
        
        // Then
        do {
            let result = try await backend.invoke(invocation)
            print("── agent loop final text: \(result.text)")
            for event in result.toolEvents {
                print("── tool: name=\(event.name ?? "?") isError=\(event.isError) "
                    + "input=\(event.input ?? "") result=\(event.result.prefix(120))")
            }
        } catch {
            print("── agent loop threw (cap or transport error): \(error)")
        }
    }
    
    @Test("stops the loop when a response without tools arrives")
    func loopTerminatesOnFirstNoToolResponse() async throws {
        // Given
        let transport = StubChatTransport([
            commandCall("echo x", id: "c1"),
            commandCall("echo y", id: "c2"),
            commandCall("echo z", id: "c3"),
            ChatCompletion(text: "final")
        ])
        let backend = Self.backend(transport)
        
        // When
        let result = try await backend.invoke(invocation(agent("echo")))
        let callCount = await transport.callCount
        
        // Then
        #expect(result.text == "final")
        #expect(callCount == 4)
        #expect(result.toolEvents.count == 3)
    }
    
    @Test("an observed turn tells the observer of each call's start, with its command line, and of its end")
    func observedTurnTellsOfEachCall() async throws {
        // Given
        let transport = StubChatTransport([commandCall("echo seen"), ChatCompletion(text: "done")])
        let observer = StubToolCallObserver(decision: .allow)
        let sut = Self.backend(transport)
        
        // When
        _ = try await sut.invoke(
            AgentInvocation(
                id: "t",
                agent: agent("echo"),
                prompt: "go",
                toolCalls: observer
            )
        )
        
        // Then
        #expect(observer.started.map(\.id) == ["c1"])
        #expect(observer.started.map(\.command) == ["echo seen"])
        #expect(observer.ended.map(\.outcome) == [ToolOutcome(output: "seen\n")])
    }
    
    @Test("a turn is told round by round: what the model wrote, then each call's start and end")
    func turnIsToldRoundByRound() async throws {
        // Given
        let call = commandCall("echo hi")
        let transport = StubChatTransport([
            ChatCompletion(text: "let me look", toolCalls: call.toolCalls, finishReason: .toolCalls),
            commandCall("ls /", id: "c2"),
            ChatCompletion(text: "done")
        ])
        let events = OrderedCollector<AgentTurnEvent>()
        let sut = Self.backend(transport)
        
        // When
        _ = try await sut.invoke(
            AgentInvocation(id: "t", agent: agent("echo"), prompt: "go", onEvent: { event in events.append(event) })
        )
        
        // Then
        let told = events.elements.map { event in
            switch event {
            case let .message(text):
                "message \(text)"
            
            case let .toolStarted(use):
                "start \(use.id) \(use.command ?? "")"
            
            case let .toolEnded(use, outcome):
                "end \(use.id) \(outcome.status)"
            
            case let .contextAdded(use, text):
                "added \(use.id) \(text)"
            }
        }
        
        #expect(told == [
            "message let me look", "start c1 echo hi", "end c1 succeeded", "start c2 ls /", "end c2 failed", "message done"
        ])
    }
    
    @Test("a fragment of an answer is not told as a message")
    func fragmentIsNoMessage() async throws {
        // Given
        let events = OrderedCollector<AgentTurnEvent>()
        let sut = Self.backend(StubChatTransport([ChatCompletion(text: "half of", finishReason: .length)]))
        
        // When
        await #expect(throws: IncompleteCompletion.self) {
            try await sut.invoke(
                AgentInvocation(id: "t", agent: agent(), prompt: "go", onEvent: { event in events.append(event) })
            )
        }
        
        // Then
        #expect(events.elements.isEmpty)
    }
    
    @Test("calls an endpoint names the same are told apart, and each is answered under the id it was made with")
    func callsOfOneNameAreToldApart() async throws {
        // Given
        let transport = StubChatTransport([
            commandCall("echo one", id: "call_0"),
            commandCall("echo two", id: "call_0"),
            commandCall("echo three", id: "call_0"),
            ChatCompletion(text: "done")
        ])
        let observer = StubToolCallObserver()
        let sut = Self.backend(transport)
        
        // When
        let result = try await sut.invoke(
            AgentInvocation(
                id: "t",
                agent: agent("echo"),
                prompt: "go",
                toolCalls: observer
            )
        )
        
        // Then
        let messages = await transport.lastMessages
        let started = observer.started.map(\.id)
        
        #expect(Set(started).count == 3)
        #expect(started.first == "call_0")
        #expect(observer.ended.map(\.use.id) == started)
        #expect(result.toolEvents.map(\.id) == started)
        #expect(messages.flatMap(\.toolCalls).map(\.id) == started)
        #expect(messages.compactMap(\.toolCallID) == started)
    }
    
    @Test("a call the observer denies does not run, and the model reads the reason")
    func deniedCallDoesNotRun() async throws {
        // Given
        let transport = StubChatTransport([commandCall("echo unseen"), ChatCompletion(text: "done")])
        let observer = StubToolCallObserver(decision: .deny(reason: "not here"))
        let sut = Self.backend(transport)
        
        // When
        let result = try await sut.invoke(
            AgentInvocation(
                id: "t",
                agent: agent("echo"),
                prompt: "go",
                toolCalls: observer
            )
        )
        
        // Then
        let answers = await transport.lastMessages.filter { message in message.role == .tool }.map(\.content.plainText)
        
        #expect(answers == ["not here"])
        #expect(result.toolEvents.map(\.isError) == [true])
        #expect(observer.ended.isEmpty)
    }
    
    @Test("what the ends of a round's calls add is one message after their answers, marked as the workflow's")
    func additionsComeAfterTheAnswersOfTheRound() async throws {
        // Given
        let first = commandCall("echo one")
        let second = ChatToolCall(id: "c2", name: "run_command", arguments: #"{"argv":["echo","two"]}"#)
        let transport = StubChatTransport([
            ChatCompletion(text: "", toolCalls: first.toolCalls + [second], finishReason: .toolCalls),
            ChatCompletion(text: "done")
        ])
        let observer = StubToolCallObserver(denying: ["c1": "not here"], adding: ["c1": "a word", "c2": "another"])
        let sut = Self.backend(transport)
        
        // When
        _ = try await sut.invoke(AgentInvocation(id: "t", agent: agent("echo"), prompt: "go", toolCalls: observer))
        
        // Then
        let messages = await transport.lastMessages
        
        #expect(messages.map(\.role) == [.user, .assistant, .tool, .tool, .user])
        #expect(
            messages.last?.content.plainText
                == "<workflow>\na word\n\nanother\n</workflow>"
        )
        #expect(observer.contextLimits == [nil, nil])
    }
    
    @Test("a call the observer allows runs though the session's permission leaves it out")
    func allowedCallRunsOutsideThePatterns() async throws {
        // Given
        let transport = StubChatTransport([commandCall("echo seen"), ChatCompletion(text: "done")])
        let observer = StubToolCallObserver(decision: .allow)
        let sut = Self.backend(transport)
        
        // When
        _ = try await sut.invoke(
            AgentInvocation(
                id: "t",
                agent: agent("ls"),
                prompt: "go",
                toolCalls: observer
            )
        )
        
        // Then
        #expect(observer.ended.map(\.outcome) == [ToolOutcome(output: "seen\n")])
    }
    
    @Test("a call the observer decides nothing of is held to the session's permission")
    func undecidedCallIsHeldToThePatterns() async throws {
        // Given
        let transport = StubChatTransport([commandCall("echo unseen"), ChatCompletion(text: "done")])
        let observer = StubToolCallObserver()
        let sut = Self.backend(transport)
        
        // When
        _ = try await sut.invoke(
            AgentInvocation(
                id: "t",
                agent: agent("ls"),
                prompt: "go",
                toolCalls: observer
            )
        )
        
        // Then
        #expect(observer.ended.map(\.outcome.status) == [.failed])
    }
    
    @Test("an observer that fails fails the turn, and the conversation still answers every call of the round")
    func failingObserverFailsTheTurnAndKeepsTheConversationWhole() async throws {
        // Given
        let first = commandCall("echo one", id: "c1")
        let second = commandCall("echo two", id: "c2")
        let transport = StubChatTransport([
            ChatCompletion(text: "", toolCalls: first.toolCalls + second.toolCalls, finishReason: .toolCalls),
            ChatCompletion(text: "recovered")
        ])
        let sut = Self.backend(transport)
        let agent = agent("echo")
        let session = sut.openSession()
        
        // When
        await #expect(throws: BackendProtocolViolation.self) {
            try await sut.invoke(
                AgentInvocation(
                    id: "t",
                    agent: agent,
                    prompt: "go",
                    session: session,
                    toolCalls: StubToolCallObserver(failure: BackendProtocolViolation("no"))
                )
            )
        }
        
        _ = try await sut.invoke(AgentInvocation(id: "next", agent: agent, prompt: "again", session: session))
        
        // Then
        let answered = await transport.lastMessages.filter { message in message.role == .tool }.map(\.toolCallID)
        
        #expect(answered == ["c1", "c2"])
    }
    
    @Test("a text told as handed over is in the conversation, though a later call of its round failed the turn")
    func textOfAFailedRoundStaysInTheConversation() async throws {
        // Given
        let calls = ["c1", "c2", "c3"].flatMap { id in commandCall("echo \(id)", id: id).toolCalls }
        let transport = StubChatTransport([
            ChatCompletion(text: "", toolCalls: calls, finishReason: .toolCalls),
            ChatCompletion(text: "recovered")
        ])
        let events = OrderedCollector<AgentTurnEvent>()
        let unread = OrderedCollector<String>()
        let sut = Self.backend(transport)
        let agent = agent("echo")
        let session = sut.openSession()
        let loop = ToolEventLoop(
            lifecycle: AgentSessionLifecycle(onToolEnd: { use, _, add in
                if use.id == "c2" { throw BackendProtocolViolation("no") }
                
                await add(AddedContext(invoke: UUID(), text: "after \(use.id)"))
            }),
            slots: FreeStepSlot(),
            onUnread: { contexts in
                for context in contexts { unread.append(context.text) }
            }
        )
        
        // When
        await #expect(throws: BackendProtocolViolation.self) {
            try await loop.run(
                telling: { event in events.append(event) },
                { toolCalls, _ in
                    _ = try await sut.invoke(
                        AgentInvocation(id: "t", agent: agent, prompt: "go", session: session, toolCalls: toolCalls)
                    )
                    
                    return AgentInvocationResult(text: "", durationMs: 0)
                }
            )
        }
        
        _ = try await sut.invoke(AgentInvocation(id: "next", agent: agent, prompt: "again", session: session))
        
        // Then
        let messages = await transport.lastMessages
        let told = events.elements.compactMap { event -> String? in
            guard case let .contextAdded(_, text) = event else { return nil }
            
            return text
        }
        
        #expect(told == ["after c1"])
        #expect(messages.map(\.role) == [.user, .assistant, .tool, .tool, .tool, .user, .user])
        #expect(messages.dropLast().last?.content.plainText == "<workflow>\nafter c1\n</workflow>")
        #expect(unread.elements == ["after c1"])
    }
    
    @Test("effort is handed to the transport as written, and left nil where unset")
    func effortIsHandedToTransport() async throws {
        // Given
        let transport = StubChatTransport([ChatCompletion(text: "one"), ChatCompletion(text: "two")])
        let sut = Self.backend(transport)
        
        // When
        _ = try await sut.invoke(invocation(try Agent(model: "local:m", effort: "high")))
        let withEffort = await transport.lastEffort
        _ = try await sut.invoke(invocation(try Agent(model: "local:m")))
        let withoutEffort = await transport.lastEffort
        
        // Then
        #expect(withEffort == "high")
        #expect(withoutEffort == nil)
    }
    
    // MARK: - Public
    // MARK: - Private
    /// A backend whose permissions `echo`, `ls` and `every` run what they are named after.
    private static func backend(_ transport: any ChatTransport) -> AgentLoopBackend {
        AgentLoopBackend(
            transport: transport,
            translator: OpenAICompatibleTranslator(
                permissions: PermissionTable(
                    [
                        "echo": try! CommandAuthorizationPolicy(patterns: ["echo *"]),
                        "ls": try! CommandAuthorizationPolicy(patterns: ["ls *"]),
                        "every": try! CommandAuthorizationPolicy(patterns: ["*"])
                    ],
                    for: .openAICompatible
                )
            )
        )
    }
    
    private func agent(_ permission: String? = nil) -> Agent {
        try! Agent(model: "local:m", permission: permission)
    }
    
    private func invocation(_ agent: Agent) -> AgentInvocation {
        AgentInvocation(id: "t", agent: agent, prompt: "go")
    }
    
    private func commandCall(_ command: String, id: String = "c1") -> ChatCompletion {
        let argv = (try? CommandAuthorizationPolicy.tokenize(command)) ?? []
        let data = try! JSONSerialization.data(withJSONObject: ["argv": argv])
        
        return ChatCompletion(
            text: "",
            toolCalls: [ChatToolCall(
                id: id,
                name: "run_command",
                arguments: String(data: data, encoding: .utf8)!)],
            finishReason: .toolCalls)
    }
}
