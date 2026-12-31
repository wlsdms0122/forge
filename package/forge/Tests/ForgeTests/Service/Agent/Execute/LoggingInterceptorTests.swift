//
//  LoggingInterceptorTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/25/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("LoggingInterceptor Tests")
struct LoggingInterceptorTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("logging-interceptor")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("a request's log says the path, the kind and the size of each attachment, and nothing of what it holds")
    func attachmentsAreLoggedWithoutWhatTheyHold() async throws {
        // Given
        let (sut, url) = try await interceptor("attached")
        let attachment = Forge.Attachment(path: "shot/a.png", data: AttachmentSample.png + Data("held-inside".utf8))
        let invocation = AgentInvocation(
            id: "t",
            agent: try Agent(model: "claude:haiku"),
            prompt: "look",
            attachments: [attachment]
        )
        
        // When
        _ = try await sut.before(invocation)
        
        // Then
        let written = try String(contentsOf: url, encoding: .utf8)
        let record = try JSONDecoder().decode(LogRecord.self, from: Data(written.utf8))
        
        #expect(
            record.payload["attachments"] == [
                ["path": "shot/a.png", "kind": "PNG", "size": .int(attachment.data.count)]
            ]
        )
        #expect(!written.contains("held-inside"))
        #expect(!written.contains(attachment.data.base64EncodedString()))
    }
    
    @Test("a request without attachments says nothing of them")
    func plainRequestSaysNothingOfAttachments() async throws {
        // Given
        let (sut, url) = try await interceptor("plain")
        
        // When
        _ = try await sut.before(AgentInvocation(id: "t", agent: try Agent(model: "claude:haiku"), prompt: "look"))
        
        // Then
        let record = try JSONDecoder().decode(LogRecord.self, from: try Data(contentsOf: url))
        
        #expect(record.payload["user_len"] == .int(4))
        #expect(record.payload["attachments"] == nil)
        #expect(record.payload["effort"] == nil)
    }
    
    @Test("effort is logged on request, response and error when set, and omitted when unset")
    func effortIsLoggedOnEveryEvent() async throws {
        // Given
        let (sut, url) = try await interceptor("effort")
        let withEffort = AgentInvocation(
            id: "a",
            agent: try Agent(model: "claude:haiku", effort: "high"),
            prompt: "look"
        )
        let withoutEffort = AgentInvocation(
            id: "b",
            agent: try Agent(model: "claude:haiku"),
            prompt: "look"
        )
        let response = BackendResponse(text: "ok", usage: nil, toolEvents: [], stdoutLength: 2, durationMs: 10)
        
        // When
        _ = try await sut.before(withEffort)
        await sut.after(withEffort, response)
        _ = await sut.onError(withEffort, BackendTimeout("slow"))
        await sut.after(withoutEffort, response)
        _ = await sut.onError(withoutEffort, BackendTimeout("slow"))
        
        // Then
        let records = try Lines.nonEmpty(try String(contentsOf: url, encoding: .utf8))
            .map { line in try JSONDecoder().decode(LogRecord.self, from: Data(line.utf8)) }
        
        #expect(records.count == 5)
        #expect(records[0].kind == "agent.request" && records[0].payload["effort"] == "high")
        #expect(records[1].kind == "agent.response" && records[1].payload["effort"] == "high")
        #expect(records[2].kind == "agent.error" && records[2].payload["effort"] == "high")
        #expect(records[3].kind == "agent.response" && records[3].payload["effort"] == nil)
        #expect(records[4].kind == "agent.error" && records[4].payload["effort"] == nil)
    }
    
    // MARK: - Public
    // MARK: - Private
    private func interceptor(_ name: String) async throws -> (sut: LoggingInterceptor, url: URL) {
        let url = try temporary.file("\(name).jsonl")
        let log = Log()
        
        await log.setSink(url)
        await log.setMaxBytes(0)
        
        return (LoggingInterceptor(log: log), url)
    }
}
