//
//  ServiceHostTests.swift
//  ForgeServiceTests
//
//  Created by JSilver on 12/26/26.
//

@testable import ForgeService
import Foundation
import Testing

@Suite("ServiceHost Tests")
struct ServiceHostTests {
    /// Answers `now` at once and to every `later` before it, and cannot keep a `fail`.
    private struct Bell: Service {
        enum Request: String, Decodable {
            case now
            case later
            case fail
        }
        
        struct NotKept: Error {}
        
        // MARK: - Property
        static let name = "bell"
        static let schema = "{}"
        
        private var waiting: [String] = []
        
        // MARK: - Initializer
        // MARK: - Public
        mutating func take(_ request: Request, as call: String, from sender: Sender) throws -> [Reply] {
            switch request {
            case .now:
                defer { waiting = [] }
                
                return [Reply(to: waiting + [call], result: ["rung": "한\n글/"])]
            
            case .later:
                waiting.append(call)
                
                return []
            
            case .fail:
                throw NotKept()
            }
        }
        
        mutating func cancel(_ call: String) throws -> [Reply] {
            waiting.removeAll { waiting in waiting == call }
            
            return [Reply(to: waiting, error: "\(call) left")]
        }
        
        // MARK: - Private
    }
    
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("a reply is one line for each call it answers, and an earlier call is answered by a later one")
    func replyIsLines() throws {
        // Given
        var sut = ServiceHost(Bell())
        
        // When
        let held = try sut.take(line: message("m-1", "later"))
        let rung = try sut.take(line: message("m-2", "now"))
        
        // Then
        #expect(held.isEmpty)
        #expect(rung.map(text) == [
            #"{"message_id":"m-1","result":{"rung":"한\n글/"}}"#,
            #"{"message_id":"m-2","result":{"rung":"한\n글/"}}"#
        ])
    }
    
    @Test("a cancellation reaches the service, and its replies go out")
    func cancellationReachesService() throws {
        // Given
        var sut = ServiceHost(Bell())
        _ = try sut.take(line: message("m-1", "later"))
        _ = try sut.take(line: message("m-2", "later"))
        
        // When
        let lines = try sut.take(line: Data(#"{"kind": "service.message_cancelled", "message_id": "m-1"}"#.utf8))
        
        // Then
        #expect(lines.map(text) == [#"{"message_id":"m-2","error":{"message":"m-1 left"}}"#])
    }
    
    @Test("a payload that does not decode is answered with where and why, and so is an envelope", arguments: [
        (#""payload": "never", "envelope": {"principal": "p", "run_id": "", "origin": {"kind": "rpc"}}"#, "'payload'"),
        (#""envelope": {"principal": "p", "run_id": "", "origin": {"kind": "rpc"}}"#, "'payload' is missing"),
        (#""payload": "now", "envelope": {"principal": "p", "run_id": ""}"#, "'envelope.origin' is missing")
    ])
    func malformedIsAnswered(content: String, reason: String) throws {
        // Given
        var sut = ServiceHost(Bell())
        
        // When
        let lines = try sut.take(line: Data(#"{"kind": "service.message", "message_id": "m-1", \#(content)}"#.utf8))
        
        // Then
        #expect(lines.count == 1)
        #expect(
            lines.first.map(text)?.hasPrefix(#"{"message_id":"m-1","error":{"message":"malformed payload: "#) == true
        )
        #expect(lines.first.map(text)?.contains(reason) == true)
    }
    
    @Test("a frame of a kind it does not know is passed over")
    func unknownFrameIsPassedOver() throws {
        // Given
        var sut = ServiceHost(Bell())
        
        // When
        let lines = try sut.take(line: Data(#"{"kind": "service.paused"}"#.utf8))
        
        // Then
        #expect(lines.isEmpty)
    }
    
    @Test("where the service throws nothing is answered")
    func throwingServiceStops() {
        // Given
        var sut = ServiceHost(Bell())
        
        // When
        let result = Result { try sut.take(line: message("m-1", "fail")) }
        
        // Then
        #expect(throws: Bell.NotKept.self) { try result.get() }
    }
    
    // MARK: - Public
    // MARK: - Private
    private func message(_ id: String, _ payload: String) -> Data {
        let envelope = #"{"principal": "p", "run_id": "r-2", "root_id": "r-1", "origin": {"kind": "workflow", "id": "r-1"}}"#
        
        return Data(
            (
                #"{"kind": "service.message", "message_id": "\#(id)", "#
                    + #""envelope": \#(envelope), "payload": "\#(payload)"}"#
            ).utf8
        )
    }
    
    private func text(_ line: Data) -> String {
        String(decoding: line, as: UTF8.self)
    }
}
