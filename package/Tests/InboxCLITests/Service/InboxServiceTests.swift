//
//  InboxServiceTests.swift
//  InboxCLITests
//
//  Created by JSilver on 12/25/26.
//

@testable import ForgeService
import Foundation
import Inbox
@testable import InboxCLI
import Testing
import TestSupport

@Suite("InboxService Tests")
struct InboxServiceTests {
    // MARK: - Property
    private let directory: TemporaryDirectory
    private let file: ReplacedFile<Ledger>
    
    // MARK: - Initializer
    init() throws {
        self.directory = try TemporaryDirectory()
        self.file = try ReplacedFile(path: directory.path("ledger.json"), name: "ledger")
    }
    
    // MARK: - Test
    @Test("an answer is acknowledged to the message that asked and to the one that answered")
    func answerIsAcknowledged() throws {
        // Given
        var sut = ServiceHost(try InboxService(file: file))
        let asked = try sut.take(line: message("m-1", #"{"ask": {"title": "이름?", "choices": []}}"#))
        let id = try #require(try file.read()?.open.first?.id)
        
        // When
        let lines = try sut.take(line: message("m-2", #"{"answer": {"id": "\#(id)", "text": "아틀라스"}}"#, run: nil))
        
        // Then
        #expect(asked.isEmpty)
        #expect(lines.map(text) == [
            #"{"message_id":"m-1","result":{"remembered":false,"text":"아틀라스"}}"#,
            #"{"message_id":"m-2","result":{}}"#
        ])
    }
    
    @Test("an answer that is taken says what it is the answer to, from a service that started again in between")
    func answerIsTaken() throws {
        // Given
        let question = #"{"title": "Which?", "choices": [{"id": "a", "title": "A"}], "group": "g", "subject": "s"}"#
        var earlier = ServiceHost(try InboxService(file: file) { Date(timeIntervalSince1970: 1) })
        let left = try earlier.take(line: message("m-1", #"{"leave": \#(question)}"#))
        let id = try #require(try file.read()?.open.first?.id)
        var sut = ServiceHost(try InboxService(file: file) { Date(timeIntervalSince1970: 2) })
        
        // When
        _ = try sut.take(line: message("m-2", #"{"answer": {"id": "\#(id)", "choice": "a"}}"#, run: nil))
        let lines = try sut.take(line: message("m-3", #"{"take": {"group": "g"}}"#))
        
        // Then
        let line = try #require(lines.first)
        let reply = try #require(JSONSerialization.jsonObject(with: line) as? [String: Any])
        let result = try #require(reply["result"] as? [String: Any])
        let answer = try #require((result["answers"] as? [[String: Any]])?.first)
        #expect(left.map(text) == [#"{"message_id":"m-1","result":{"id":"\#(id)"}}"#])
        #expect(result["remaining"] as? Int == 0)
        #expect(Set(answer.keys) == [
            "id", "title", "choices", "subject", "from", "asked_at", "choice", "remembered", "answered_at"
        ])
        #expect(answer["title"] as? String == "Which?")
        #expect(answer["choice"] as? String == "a")
        #expect(answer["asked_at"] as? String == "1970-01-01T00:00:01Z")
        #expect(answer["answered_at"] as? String == "1970-01-01T00:00:02Z")
        #expect(try file.read()?.answered.isEmpty == true)
    }
    
    @Test("a change is in the file by the time it is answered, and what changes nothing leaves the file alone")
    func changeIsKept() throws {
        // Given
        var sut = ServiceHost(try InboxService(file: file))
        _ = try sut.take(line: message("m-1", #"{"ask": {"title": "Run?", "choices": []}}"#))
        let kept = try #require(try file.read())
        try file.write(Ledger())
        
        // When
        _ = try sut.take(line: message("m-2", #"{"list": {}}"#))
        
        // Then
        #expect(kept.open.map(\.title) == ["Run?"])
        #expect(try file.read() == Ledger())
    }
    
    @Test("a payload that does not read is answered with an error that says what is wrong", arguments: [
        (#"{"ask": {"title": "Run?"}}"#, "malformed payload: 'payload.ask.choices' is missing"),
        (#"{"wait": {"revision": "one"}}"#, "'payload.wait.revision'"),
        (#"{"answer": {"id": "q", "remeber": true}}"#, "unknown key 'remeber' in 'answer'"),
        (#"{}"#, "it holds one of: ask, leave, take, withdraw, list, wait, answer, forget"),
        (#"{"answer": {"id": "q", "choice": "allow"}}"#, "no question 'q'")
    ])
    func malformedPayloadIsAnswered(payload: String, reason: String) throws {
        // Given
        var sut = ServiceHost(try InboxService(file: file))
        
        // When
        let lines = try sut.take(line: message("m-1", payload, run: nil))
        
        // Then
        let line = try #require(lines.first)
        let answer = try #require(try JSONSerialization.jsonObject(with: line) as? [String: Any])
        let error = try #require(answer["error"] as? [String: String])
        #expect(lines.count == 1)
        #expect(answer["message_id"] as? String == "m-1")
        #expect(error["message"]?.contains(reason) == true, "\(error)")
    }
    
    @Test("a message_cancelled closes the question, and a frame of another kind is passed over")
    func cancellationCloses() throws {
        // Given
        var sut = ServiceHost(try InboxService(file: file))
        _ = try sut.take(line: message("m-1", #"{"ask": {"title": "Run?", "choices": []}}"#))
        
        // When
        let unknown = try sut.take(line: Data(#"{"kind": "service.paused", "service": "inbox"}"#.utf8))
        let before = try #require(try file.read())
        _ = try sut.take(
            line: Data(#"{"kind": "service.message_cancelled", "service": "inbox", "message_id": "m-1"}"#.utf8)
        )
        
        // Then
        #expect(unknown.isEmpty)
        #expect(before.open.count == 1)
        #expect(try file.read()?.closed.map(\.outcome) == [.unanswered])
    }
    
    @Test("a service that starts again closes what was open, and keeps the rest")
    func startingAgainClosesOpen() throws {
        // Given
        let ledger = try Ledger.sample()
        try file.write(ledger)
        
        // When
        var sut = ServiceHost(try InboxService(file: file) { Date(timeIntervalSince1970: 180) })
        let lines = try sut.take(line: message("m-1", #"{"list": {}}"#))
        
        // Then
        let kept = try #require(try file.read())
        #expect(lines.count == 1)
        #expect(kept.open.isEmpty)
        #expect(kept.closed.map(\.question.id) == ["answered", "left", "open"])
        #expect(kept.closed.last?.outcome == .unanswered)
        #expect(kept.closed.last?.closedAt == Date(timeIntervalSince1970: 180))
        #expect(kept.remembered == ledger.remembered)
    }
    
    @Test("a service does not start on a file that does not read, and leaves it as it is")
    func unreadableFileStops() throws {
        // Given
        let path = directory.path("ledger.json")
        try Data("not a ledger".utf8).write(to: URL(fileURLWithPath: path))
        
        // When
        let sut = Result { try InboxService(file: file) }
        
        // Then
        #expect(throws: ReplacedFileError.self) { try sut.get() }
        #expect(try String(contentsOfFile: path, encoding: .utf8) == "not a ledger")
    }
    
    @Test("where the file cannot be written nothing is answered")
    func unwritableFileStops() throws {
        // Given
        var sut = ServiceHost(try InboxService(file: file))
        try FileManager.default.removeItem(at: directory.url)
        
        // When
        let result = Result {
            try sut.take(line: message("m-1", #"{"ask": {"title": "Run?", "choices": []}}"#))
        }
        
        // Then
        #expect(throws: ReplacedFileError.self) { try result.get() }
    }
    
    @Test("the schema forge is given names the payloads that are taken")
    func schemaNamesPayloads() throws {
        // Given
        let sut = ServiceSchema.text
        
        // When
        let schema = try JSONSerialization.jsonObject(with: Data(sut.utf8)) as? [String: Any]
        
        // Then
        let actions = try #require(schema?["actions"] as? [[String: Any]])
        let kinds = actions.compactMap { action in action["kind"] as? String }
        #expect(kinds == ["ask", "leave", "take", "withdraw", "list", "wait", "answer", "forget"])
    }
    
    // MARK: - Public
    // MARK: - Private
    private func message(_ id: String, _ payload: String, run: String? = "r-1") -> Data {
        let root = run.map { run in #", "root_id": "\#(run)""# } ?? ""
        let envelope = #"{"principal": "p", "run_id": "\#(run ?? "")", "origin": {"kind": "rpc"}\#(root), "id": "n-1"}"#
        let head = #""kind": "service.message", "service": "inbox", "message_id": "\#(id)""#
        
        return Data(#"{\#(head), "envelope": \#(envelope), "payload": \#(payload)}"#.utf8)
    }
    
    private func text(_ line: Data) -> String {
        String(decoding: line, as: UTF8.self)
    }
}
