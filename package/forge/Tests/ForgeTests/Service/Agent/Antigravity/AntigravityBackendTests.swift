//
//  AntigravityBackendTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("AntigravityBackend Tests")
struct AntigravityBackendTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("a first turn opens a conversation, and the next goes on in it")
    func turnsShareAConversation() async throws {
        // Given
        let agy = try FakeAgy()
        defer { agy.remove() }
        let sut = AntigravityBackend(executable: agy.executable.path)
        let session = sut.openSession()
        
        // When
        let first = try await sut.invoke(invocation("-one\n\"two\"", session: session))
        let second = try await sut.invoke(invocation("three", session: session))
        
        // Then
        #expect([first.text, second.text] == ["answer 1", "answer 2"])
        let calls = try agy.calls()
        #expect(
            calls[0].arguments == [
                "--input-format", "stream-json", "--output-format", "stream-json", "--no-server", "--model", "m"
            ]
        )
        #expect(calls[1].arguments == calls[0].arguments + ["--conversation", "conversation-1"])
        let line = try JSONDecoder().decode(JSONValue.self, from: Data(calls[0].input.utf8))
        #expect(line == ["event": "user", "message": ["content": "-one\n\"two\""]])
        #expect(calls[0].input.split(separator: "\n").count == 1)
    }
    
    @Test("a turn counts its own requests, and the conversation is as large as the last read and wrote")
    func usageIsOfTheTurn() async throws {
        // Given
        let agy = try FakeAgy()
        defer { agy.remove() }
        let sut = AntigravityBackend(executable: agy.executable.path)
        
        // When
        let response = try await sut.invoke(invocation("one"))
        
        // Then
        #expect(
            response.usage == AgentUsage(
                inputTokens: 10,
                outputTokens: 2,
                cacheReadTokens: 100,
                reasoningOutputTokens: 1
            )
        )
        #expect(response.contextTokens == 112)
        #expect(!response.isCompacted)
    }
    
    @Test("a kept session is found again by its record")
    func recordFindsTheConversation() async throws {
        // Given
        let agy = try FakeAgy()
        defer { agy.remove() }
        let sut = AntigravityBackend(executable: agy.executable.path)
        let session = sut.openSession()
        _ = try await sut.invoke(invocation("one", session: session))
        
        // When
        let record = try sut.record(of: session)
        _ = try await sut.invoke(invocation("two", session: sut.session(from: record)))
        
        // Then
        let folder = try #require((session as? AntigravitySession)?.folderName)
        #expect(record == ["conversation_id": "conversation-1", "turn_index": 1, "folder": .string(folder)])
        #expect(try agy.calls()[1].arguments.suffix(2) == ["--conversation", "conversation-1"])
    }
    
    @Test("a record written before it named a folder still finds the conversation")
    func recordWithoutAFolderFindsTheConversation() async throws {
        // Given
        let agy = try FakeAgy()
        defer { agy.remove() }
        let sut = AntigravityBackend(executable: agy.executable.path)
        
        // When
        let session = try sut.session(from: ["conversation_id": "conversation-1", "turn_index": 1])
        _ = try await sut.invoke(invocation("two", session: session))
        
        // Then
        #expect(try agy.calls()[0].arguments.suffix(2) == ["--conversation", "conversation-1"])
    }
    
    @Test("the turns of a session are given one folder, its kept record's too, and another session is given another")
    func sessionKeepsItsFolder() async throws {
        // Given
        let agy = try FakeAgy()
        defer { agy.remove() }
        let sut = backend(agy, permission: ["--agent", "forge-read"])
        let session = sut.openSession()
        
        // When
        _ = try await sut.invoke(invocation("one", permission: "p", session: session))
        _ = try await sut.invoke(invocation("two", permission: "p", session: session))
        let kept = try sut.session(from: sut.record(of: session))
        _ = try await sut.invoke(invocation("three", permission: "p", session: kept))
        _ = try await sut.invoke(invocation("one", permission: "p", session: sut.openSession()))
        
        // Then
        let folders = try agy.calls().map { call in try folder(of: call) }
        #expect(Set(folders.prefix(3)).count == 1)
        #expect(folders[3] != folders[0])
    }
    
    @Test("a folder an ended forge left behind is made anew")
    func leftFolderIsMadeAnew() async throws {
        // Given
        let agy = try FakeAgy()
        defer { agy.remove() }
        let sut = backend(agy, permission: ["--agent", "forge-read"])
        let session = AntigravitySession()
        _ = try AntigravityDirectory(
            name: session.folderName,
            agent: AntigravityAgent(rawValue: "forge-write"),
            hooks: ["left": true]
        )
        
        // When
        _ = try await sut.invoke(invocation("one", permission: "p", session: session))
        
        // Then
        let call = try #require(try agy.calls().first)
        #expect(call.files == ["./.agents/agents/forge-read.md"])
        #expect(try !FileManager.default.fileExists(atPath: folder(of: call)))
    }
    
    @Test("a conversation agy does not have is lost, and another failure is not")
    func missingConversationIsLost() async throws {
        // Given
        let agy = try FakeAgy()
        defer { agy.remove() }
        let sut = AntigravityBackend(executable: agy.executable.path)
        let session = sut.openSession()
        _ = try await sut.invoke(invocation("one", session: session))
        try agy.lose("conversation-1")
        
        // When, Then
        await #expect(throws: BackendSessionLost.self) {
            _ = try await sut.invoke(invocation("two", session: session))
        }
        let failure = await #expect(throws: BackendNonzeroExit.self) {
            _ = try await AntigravityBackend(executable: "/nowhere/agy").invoke(invocation("one"))
        }
        #expect(failure?.exitCode == 127)
    }
    
    @Test("a turn agy compacted in says so, and leaves the size of the conversation unknown")
    func compactedTurnSaysSo() async throws {
        // Given
        let agy = try FakeAgy()
        defer { agy.remove() }
        let sut = AntigravityBackend(executable: agy.executable.path)
        let session = sut.openSession()
        _ = try await sut.invoke(invocation("one", session: session))
        
        // When
        let response = try await sut.invoke(invocation("/compact", session: session))
        
        // Then
        #expect(response.isCompacted)
        #expect(response.contextTokens == nil)
        #expect(response.text.isEmpty)
    }
    
    @Test("a turn that ends at a refused tool returns an empty text")
    func turnMayEndWithoutAText() async throws {
        // Given
        let agy = try FakeAgy(steps: [
            #""step_index":1,"state":"DONE","step_type":"agent_response","text_delta":"I run it.\n""#,
            #""step_index":2,"state":"ACTIVE","step_type":"tool","tool_name":"run_command","tool_info":{"name":"run_command","parameters":{"CommandLine":"ls"}}"#,
            #""step_index":2,"state":"ERROR","step_type":"tool","tool_name":"run_command","tool_info":{"name":"run_command","parameters":{"CommandLine":"ls"},"error":{"type":"TOOL_ERROR","message":"refused"}}"#
        ])
        defer { agy.remove() }
        let sut = AntigravityBackend(executable: agy.executable.path)
        
        // When
        let response = try await sut.invoke(invocation("one"))
        
        // Then
        #expect(response.text.isEmpty)
        #expect(response.toolEvents.map(\.result) == ["refused"])
    }
    
    @Test("a stream that is not whole fails the turn though agy exits well", arguments: [
        #"echo '{"event":"init","conversation_id":"c","init":{}}'"#,
        #"echo '{"event":"result","result":{"status":"SUCCESS"}}'"#,
        #"echo '{"event":"init","conversation_id":"c","init":{}}'; echo 'no event'; echo '{"event":"result","result":{"status":"SUCCESS"}}'"#
    ])
    func incompleteStreamFails(script: String) async throws {
        // Given
        let executable = FileManager.default.temporaryDirectory.appendingPathComponent("agy-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: executable) }
        try "#!/bin/sh\ncat > /dev/null\n\(script)\n".write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        let sut = AntigravityBackend(executable: executable.path)
        
        // When, Then
        await #expect(throws: BackendProtocolViolation.self) { _ = try await sut.invoke(invocation("one")) }
    }
    
    @Test("a cancelled turn ends its process and is a cancellation")
    func cancellationEndsTheTurn() async throws {
        // Given
        let agy = try FakeAgy(holdsTurns: true)
        defer { agy.remove() }
        let sut = AntigravityBackend(executable: agy.executable.path)
        let turn = Task { try await sut.invoke(invocation("one")) }
        try await agy.heldTurn()
        
        // When
        turn.cancel()
        
        // Then
        await #expect(throws: CancellationError.self) { _ = try await turn.value }
        #expect(try !agy.isHoldingTurn())
    }
    
    @Test("a permission that names an agent of Forge's goes with its definition, which is gone after the turn", arguments: [
        ("read", "forge-read"),
        ("write", "forge-write")
    ])
    func shippedAgentGoesWithItsDefinition(permission: String, agent: String) async throws {
        // Given
        let agy = try FakeAgy()
        defer { agy.remove() }
        let words = try #require(Permission.shipped[permission]?[.antigravity])
        let sut = AntigravityBackend(
            executable: agy.executable.path,
            translator: AntigravityTranslator(permissions: PermissionTable([permission: words], for: .antigravity))
        )
        
        // When
        _ = try await sut.invoke(
            AgentInvocation(id: "t", agent: Agent(model: "agy:m", permission: permission), prompt: "one")
        )
        
        // Then
        let call = try #require(try agy.calls().first)
        #expect(call.files == ["./.agents/agents/\(agent).md"])
        #expect(call.arguments.suffix(words.count) == words[...])
        #expect(try !FileManager.default.fileExists(atPath: folder(of: call)))
    }
    
    @Test("a conversation is not gone on with under another agent, whose tools it would not have", arguments: [
        ([], ["--agent", "forge-read"]),
        (["--agent", "forge-read"], []),
        (["--agent", "forge-read"], ["--agent", "forge-write"])
    ])
    func otherAgentIsRefused(before: [String], after: [String]) async throws {
        // Given
        let agy = try FakeAgy()
        defer { agy.remove() }
        let opening = backend(agy, permission: before)
        let session = opening.openSession()
        _ = try await opening.invoke(invocation("one", permission: "p", session: session))
        let sut = backend(agy, permission: after)
        let kept = try sut.session(from: opening.record(of: session))
        
        // When, Then
        await #expect(throws: AgentValidationError.self) {
            _ = try await sut.invoke(invocation("two", permission: "p", session: kept))
        }
        _ = try await opening.invoke(invocation("two", permission: "p", session: kept))
        #expect(try agy.calls().count == 2)
    }
    
    @Test("effort is handed as --effort verbatim beside the model, and left out emits none")
    func effortIsHandedVerbatim() async throws {
        // Given
        let agy = try FakeAgy()
        defer { agy.remove() }
        let sut = AntigravityBackend(executable: agy.executable.path)
        
        // When
        _ = try await sut.invoke(
            AgentInvocation(
                id: "t",
                agent: try Agent(model: "agy:gemini-4-neon-high", effort: "low"),
                prompt: "one"
            )
        )
        _ = try await sut.invoke(invocation("two"))
        
        // Then
        let calls = try agy.calls()
        #expect(
            calls[0].arguments == [
                "--input-format", "stream-json", "--output-format", "stream-json", "--no-server",
                "--model", "gemini-4-neon-high", "--effort", "low"
            ]
        )
        #expect(!calls[1].arguments.contains("--effort"))
    }
    
    // MARK: - Public
    // MARK: - Private
    private func folder(of call: FakeAgy.Call) throws -> String {
        try #require(call.arguments.firstIndex(of: "--add-dir").map { index in call.arguments[index + 1] })
    }
    
    private func backend(_ agy: FakeAgy, permission words: [String]) -> AntigravityBackend {
        AntigravityBackend(
            executable: agy.executable.path,
            translator: AntigravityTranslator(permissions: PermissionTable(["p": words], for: .antigravity))
        )
    }
    
    private func invocation(
        _ prompt: String,
        permission: String? = nil,
        session: (any BackendSession)? = nil
    ) throws -> AgentInvocation {
        AgentInvocation(
            id: "t",
            agent: try Agent(model: "agy:m", permission: permission),
            prompt: prompt,
            session: session
        )
    }
}
