//
//  AntigravityBackendHookTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("AntigravityBackendHook Tests")
struct AntigravityBackendHookTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("a turn without a tool handler asks agy for no hooks and hands it none")
    func turnWithoutAHandlerHasNoHooks() async throws {
        // Given
        let agy = try FakeAgy(hooks: .none)
        defer { agy.remove() }
        let sut = AntigravityBackend(executable: agy.executable.path)
        
        // When
        _ = try await sut.invoke(invocation(observer: nil))
        
        // Then
        #expect(agy.questions().isEmpty)
        let calls = try agy.calls()
        #expect(calls.map(\.files) == [[]])
        #expect(calls.first?.hookVariable == nil)
    }
    
    @Test("a turn without a tool handler strips FORGE_HOOK from the child environment")
    func turnWithoutAHandlerStripsHookVariable() async throws {
        // Given
        let agy = try FakeAgy(hooks: .none)
        defer { agy.remove() }
        let sut = AntigravityBackend(executable: agy.executable.path)
        let agent = try Agent(model: "agy:m", environment: [BackendHookRelay.environmentVariable: "leaked"])
        
        // When
        _ = try await sut.invoke(AgentInvocation(id: "t", agent: agent, prompt: "one"))
        
        // Then
        let calls = try agy.calls()
        #expect(calls.count == 1)
        #expect(calls[0].hookVariable == nil)
    }
    
    @Test("the turns of a session are each handed the hooks, a fresh FORGE_HOOK, and one shared folder")
    func sessionIsAskedOnce() async throws {
        // Given
        let agy = try FakeAgy()
        defer { agy.remove() }
        let sut = AntigravityBackend(executable: agy.executable.path)
        let session = sut.openSession()
        
        // When
        _ = try await sut.invoke(invocation(observer: StubToolCallObserver(), session: session))
        _ = try await sut.invoke(invocation(observer: StubToolCallObserver(), session: session))
        
        // Then
        let calls = try agy.calls()
        let firstHook = try #require(calls[0].hookVariable)
        let secondHook = try #require(calls[1].hookVariable)
        let folders = try calls.map { call in
            let option = try #require(call.arguments.firstIndex(of: "--add-dir"))
            
            return call.arguments[option + 1]
        }
        
        #expect(agy.questions().count == 1)
        #expect(agy.questionHookVariable() == nil)
        #expect(calls.map(\.files) == [["./.agents/hooks.json"], ["./.agents/hooks.json"]])
        #expect(!firstHook.isEmpty)
        #expect(!secondHook.isEmpty)
        #expect(firstHook != secondHook)
        #expect(folders[0] == folders[1])
    }
    
    @Test("an agy that would not run the hooks is not started on the turn, and the failure says why", arguments: [
        (FakeAgy.HookAnswer.disabled, "it holds the one of PreToolUse as disabled"),
        (.none, "it does not hold the one of PreToolUse"),
        (.refusing, "error: unknown command")
    ])
    func agyThatWouldNotRunTheHooksIsNotStarted(answer: FakeAgy.HookAnswer, reason: String) async throws {
        // Given
        let agy = try FakeAgy(hooks: answer)
        defer { agy.remove() }
        let sut = AntigravityBackend(executable: agy.executable.path)
        
        // When
        let refusal = await #expect(throws: BackendHookUnsupported.self) {
            _ = try await sut.invoke(invocation(observer: StubToolCallObserver()))
        }
        
        // Then
        #expect(refusal?.message.contains(reason) == true, "\(refusal?.message ?? "")")
        #expect(try agy.calls().isEmpty)
    }
    
    @Test("a call no hook ended ends as the stream has it, and what was said is told")
    func callOfTheStreamStandsInTheTurn() async throws {
        // Given
        let agy = try FakeAgy(steps: [
            #""step_index":1,"state":"DONE","step_type":"tool","tool_name":"list_dir","tool_info":{"name":"list_dir","parameters":{},"output":"a"}"#,
            #""step_index":2,"state":"DONE","step_type":"agent_response","text_delta":"done\n""#
        ])
        defer { agy.remove() }
        let events = OrderedCollector<AgentTurnEvent>()
        let sut = AntigravityBackend(executable: agy.executable.path)
        
        // When
        let response = try await sut.invoke(
            invocation(observer: StubToolCallObserver(), onEvent: { event in events.append(event) })
        )
        
        // Then
        #expect(response.toolEvents.map(\.name) == ["list_dir"])
        #expect(events.elements == [.message("done")])
    }
    
    // MARK: - Public
    // MARK: - Private
    private func invocation(
        observer: StubToolCallObserver?,
        session: (any BackendSession)? = nil,
        onEvent: AgentInvocation.EventHandler? = nil
    ) throws -> AgentInvocation {
        AgentInvocation(
            id: "t",
            agent: try Agent(model: "agy:m"),
            prompt: "one",
            session: session,
            toolCalls: observer,
            onEvent: onEvent
        )
    }
}
