//
//  CodexBackendHookTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("CodexBackendHook Tests")
struct CodexBackendHookTests {
    // MARK: - Property
    private static let permissions = PermissionTable(["read": ["-c", "sandbox_mode=\"read-only\""]], for: .codex)
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("a turn without a tool handler asks nothing and hands codex what it did before there were hooks")
    func turnWithoutAHandlerIsAsItWas() async throws {
        // Given
        let codex = try FakeCodex(hooks: .off)
        defer { codex.remove() }
        let sut = Self.backend(codex)
        
        // When
        _ = try await sut.invoke(Self.invocation(at: codex, observer: nil))
        
        // Then
        #expect(try codex.questions().isEmpty)
        #expect(
            try codex.calls().map(\.arguments) == [
                [
                    "exec", "--json", "--skip-git-repo-check",
                    "-c", "sandbox_mode=\"read-only\"",
                    "-c", "shell_environment_policy.inherit=\"all\"",
                    "-c", "shell_environment_policy.ignore_default_excludes=true",
                    "-c", #"shell_environment_policy.include_only=["FORGE_*","HOME","LANG","PATH","TERM","TMPDIR"]"#,
                    "-"
                ]
            ]
        )
    }
    
    @Test("what codex says is told whether or not its hooks run", arguments: [true, false])
    func messageIsToldWithHooksOrWithout(isObserved: Bool) async throws {
        // Given
        let codex = try FakeCodex()
        defer { codex.remove() }
        let events = OrderedCollector<AgentTurnEvent>()
        let sut = Self.backend(codex)
        
        // When
        _ = try await sut.invoke(
            Self.invocation(
                at: codex,
                observer: isObserved ? StubToolCallObserver() : nil,
                onEvent: { event in events.append(event) }
            )
        )
        
        // Then
        #expect(events.elements == [.message("answer 1")])
    }
    
    @Test("a turn of a tool handler hands codex the hooks, trusted by the hashes codex gave, as it was asked of them")
    func turnOfAHandlerHandsTheTrustedHooks() async throws {
        // Given
        let codex = try FakeCodex()
        defer { codex.remove() }
        let sut = Self.backend(codex, forge: "/a folder/forge")
        
        // When
        _ = try await sut.invoke(Self.invocation(at: codex, observer: StubToolCallObserver()))
        
        // Then
        let call = try #require(try codex.calls().first)
        let turn = call.arguments
        let questions = try codex.questions()
        let name = try #require(call.hookVariable)
        let handler = #"[{matcher="*",hooks=[{type="command",command="'/a folder/forge' hook",timeout=86400,onFailure="block",additionalContextLimit=0}]}]"#
        let state = #"hooks.state={"/<session-flags>/config.toml:pre_tool_use:0:0"={trusted_hash="sha256:pre"},"/<session-flags>/config.toml:post_tool_use:0:0"={trusted_hash="sha256:post"}}"#
        
        #expect(!name.isEmpty)
        #expect(turn.contains("hooks.PreToolUse=\(handler)"), "\(turn)")
        #expect(turn.contains("hooks.PostToolUse=\(handler)"), "\(turn)")
        #expect(turn.contains(state), "\(turn)")
        #expect(!turn.contains("--dangerously-bypass-hook-trust"))
        #expect(questions.count == 2)
        // The last question is under the turn's own settings.
        #expect(questions.last?.dropLast() == turn.dropFirst(3).dropLast())
    }
    
    @Test("a turn without a tool handler strips FORGE_HOOK from the codex process environment")
    func turnWithoutAHandlerStripsHookVariable() async throws {
        // Given
        let codex = try FakeCodex(hooks: .off)
        defer { codex.remove() }
        let sut = Self.backend(codex)
        let agent = try Agent(
            model: "codex",
            permission: "read",
            workingDirectory: codex.directory.path,
            environment: [BackendHookRelay.environmentVariable: "leaked"]
        )
        
        // When
        _ = try await sut.invoke(AgentInvocation(id: "t", agent: agent, prompt: "go"))
        
        // Then
        let call = try #require(try codex.calls().first)
        #expect(call.hookVariable == nil)
    }
    
    @Test("a turn that takes a thread up is handed the hooks too")
    func resumedTurnIsHandedTheHooks() async throws {
        // Given
        let codex = try FakeCodex()
        defer { codex.remove() }
        let sut = Self.backend(codex)
        let session = CodexSession(threadIdentifier: "thread-7", turnIndex: 1)
        
        // When
        _ = try await sut.invoke(Self.invocation(at: codex, observer: StubToolCallObserver(), session: session))
        
        // Then
        let call = try #require(try codex.calls().first)
        let turn = call.arguments
        let name = try #require(call.hookVariable)
        
        #expect(turn.contains("resume"))
        #expect(!name.isEmpty)
        #expect(turn.contains { argument in argument.hasPrefix("hooks.PreToolUse=") })
    }
    
    @Test("a codex that would not run the hooks is not started on the turn, and the failure says why", arguments: [
        ("0.179.0", FakeCodex.HookAnswer.off, "turn hooks off"),
        ("0.179.0", .distrusting, "it holds the one of preToolUse as modified"),
        ("0.179.0", .misconfigured, "string values must be quoted"),
        ("0.179.0", .refusing, "unexpected argument '--profile' found"),
        ("0.172.9", .trusting, "codex 0.172.9 runs a tool whose hook failed")
    ])
    func codexThatWouldNotRunTheHooksIsNotStarted(
        version: String,
        answer: FakeCodex.HookAnswer,
        reason: String
    ) async throws {
        // Given
        let codex = try FakeCodex(version: version, hooks: answer)
        defer { codex.remove() }
        let sut = Self.backend(codex)
        
        // When
        let refusal = await #expect(throws: BackendHookUnsupported.self) {
            try await sut.invoke(Self.invocation(at: codex, observer: StubToolCallObserver()))
        }
        
        // Then
        #expect(refusal?.message.contains(reason) == true, "\(refusal?.message ?? "")")
        #expect(try codex.calls().isEmpty)
    }
    
    @Test("the first codex that blocks on a failed hook is taken, and so is one before its release", arguments: [
        "0.173.0",
        "0.181.0-alpha.15",
        "1.0.0"
    ])
    func versionsThatBlockAreTaken(version: String) async throws {
        // Given
        let codex = try FakeCodex(version: version)
        defer { codex.remove() }
        let sut = Self.backend(codex)
        
        // When
        let response = try await sut.invoke(Self.invocation(at: codex, observer: StubToolCallObserver()))
        
        // Then
        #expect(response.text == "answer 1")
    }
    
    @Test("a permission that moves codex to another folder is refused, since the question does not follow it", arguments: [
        "--cd", "-C"
    ])
    func permissionThatMovesCodexIsRefused(option: String) async throws {
        // Given
        let codex = try FakeCodex()
        defer { codex.remove() }
        let sut = Self.backend(codex, permissions: PermissionTable(["read": [option, "/"]], for: .codex))
        
        // When
        let refusal = await #expect(throws: BackendHookUnsupported.self) {
            try await sut.invoke(Self.invocation(at: codex, observer: StubToolCallObserver()))
        }
        
        // Then
        #expect(refusal?.message.contains(option) == true)
        #expect(try codex.calls().isEmpty)
    }
    
    @Test("a turn whose handler fails ends its process and fails as the handler did")
    func failedHandlerEndsTheTurn() async throws {
        // Given
        let codex = try FakeCodex(holdsTurns: true)
        defer { codex.remove() }
        let thread = try CodexHookFixture()
        defer { thread.remove() }
        let relay = BackendHookRelay()
        let sut = Self.backend(codex, relay: relay)
        let observer = StubToolCallObserver(failure: BackendProtocolViolation("the handler failed"))
        let started = ContinuousClock.now
        
        // When
        let invocation = try Self.invocation(at: codex, observer: observer)
        let turn = Task { try await sut.invoke(invocation) }
        let held = try await codex.heldTurn()
        let name = try #require(held.hookVariable)
        let reply = try await relay.call(name, payload: thread.start("c1"))
        
        // Then
        let failure = await #expect(throws: BackendProtocolViolation.self) { try await turn.value }
        
        #expect(failure?.message == "the handler failed")
        #expect(reply.output.contains(#""permissionDecision":"deny""#))
        #expect(ContinuousClock.now - started < .seconds(30), "the process ends before the minute it would sleep")
        await #expect(throws: BackendHookUnknown.self) { try await relay.call(name, payload: thread.start("c2")) }
    }
    
    // MARK: - Public
    // MARK: - Private
    private static func backend(
        _ codex: FakeCodex,
        forge: String = "/bin/forge",
        relay: BackendHookRelay? = nil,
        permissions: PermissionTable<[String]> = permissions
    ) -> CodexBackend {
        CodexBackend(
            executable: codex.executable.path,
            translator: CodexTranslator(permissions: permissions),
            hooks: relay ?? BackendHookRelay(executable: forge)
        )
    }
    
    private static func invocation(
        at codex: FakeCodex,
        observer: StubToolCallObserver?,
        session: CodexSession? = nil,
        onEvent: AgentInvocation.EventHandler? = nil
    ) throws -> AgentInvocation {
        AgentInvocation(
            id: "t",
            agent: try Agent(model: "codex", permission: "read", workingDirectory: codex.directory.path),
            prompt: "go",
            session: session,
            toolCalls: observer,
            onEvent: onEvent
        )
    }
}
