//
//  MailboxServiceTests.swift
//  MailboxCLITests
//
//  Created by JSilver on 12/26/26.
//

@testable import ForgeService
import Foundation
import Mailbox
@testable import MailboxCLI
import Testing
import TestSupport

@Suite("MailboxService Tests")
struct MailboxServiceTests {
    // MARK: - Property
    private let directory: TemporaryDirectory
    private let file: ReplacedFile<Ledger>
    
    // MARK: - Initializer
    init() throws {
        self.directory = try TemporaryDirectory()
        self.file = try ReplacedFile(path: directory.path("mailbox.json"), name: "ledger")
    }
    
    // MARK: - Test
    @Test("a send is answered with the id, and a take with the letters and what is known of the author, no origin")
    func answersAreData() throws {
        // Given
        var sut = try host()
        
        // When
        let sent = try sut.take(line: message("m-1", #"{"send": {"to": "a", "text": "\"한\"\n> b", "name": "lane-2"}}"#))
        _ = try sut.take(line: message("m-2", #"{"send": {"to": "a", "text": "t"}}"#, run: nil))
        let taken = try sut.take(line: message("m-3", #"{"take": {"name": "a"}}"#))
        let empty = try sut.take(line: message("m-4", #"{"take": {"name": "a"}}"#))
        
        // Then
        #expect(sent.map(text) == [#"{"message_id":"m-1","result":{"id":"l-1"}}"#])
        #expect(taken.map(text) == [
            #"{"message_id":"m-3","result":{"letters":["#
                + #"{"from":{"root":"r-0","run":"r-1","says":"lane-2"},"id":"l-1","sent_at":"1970-01-01T00:01:00Z","text":"\"한\"\n> b"},"#
                + #"{"from":{},"id":"l-2","sent_at":"1970-01-01T00:01:00Z","text":"t"}],"remaining":0}}"#
        ])
        #expect(empty.map(text) == [#"{"message_id":"m-4","result":{"letters":[],"remaining":0}}"#])
    }
    
    @Test("list gives what waits by name and what was delivered, with the origins, and takes nothing")
    func listTakesNothing() throws {
        // Given
        var sut = try host()
        _ = try sut.take(line: message("m-1", #"{"send": {"to": "a", "text": "one", "name": "lane-2"}}"#))
        _ = try sut.take(line: message("m-2", #"{"take": {"name": "a"}}"#, run: nil))
        _ = try sut.take(line: message("m-3", #"{"send": {"to": "b", "text": "two"}}"#))
        let list = message("m-4", #"{"list": {}}"#)
        
        // When
        let lines = try sut.take(line: list)
        let again = try sut.take(line: list)
        
        // Then
        let origin = #""origin":{"id":"r-0","kind":"workflow"}"#
        let time = "1970-01-01T00:01:00Z"
        #expect(again == lines)
        #expect(lines.map(text) == [
            #"{"message_id":"m-4","result":{"delivered":["#
                + #"{"from":{\#(origin),"root":"r-0","run":"r-1","says":"lane-2"},"id":"l-1","sent_at":"\#(time)","#
                + #""taken_at":"\#(time)","taken_from":{"origin":{"kind":"rpc"}},"text":"one","to":"a"}],"#
                + #""waiting":{"b":[{"from":{\#(origin),"root":"r-0","run":"r-1"},"id":"l-2","sent_at":"\#(time)","text":"two"}]}}}"#
        ])
    }
    
    @Test("a change is in the file once it is answered, and what changes nothing leaves the file alone", arguments: [
        #"{"list": {}}"#,
        #"{"take": {"name": "nobody"}}"#,
        #"{"send": {"to": "a"}}"#
    ])
    func changeIsKept(unchanging: String) throws {
        // Given
        var sut = try host()
        _ = try sut.take(line: message("m-1", #"{"send": {"to": "a", "text": "one"}}"#))
        let kept = try #require(try file.read())
        try file.write(Ledger())
        
        // When
        _ = try sut.take(line: message("m-2", unchanging))
        
        // Then
        #expect(kept.waiting["a"]?.map(\.text) == ["one"])
        #expect(try file.read() == Ledger())
    }
    
    @Test("a service that starts again has what waited and what was delivered, and numbers on")
    func startingAgainKeeps() throws {
        // Given
        var before = try host()
        _ = try before.take(line: message("m-1", #"{"send": {"to": "a", "text": "one"}}"#))
        _ = try before.take(line: message("m-2", #"{"take": {"name": "a"}}"#))
        _ = try before.take(line: message("m-3", #"{"send": {"to": "a", "text": "two"}}"#))
        let kept = try file.read()
        
        // When
        var sut = try host()
        let sent = try sut.take(line: message("m-4", #"{"send": {"to": "a", "text": "three"}}"#))
        
        // Then
        let ledger = try #require(try file.read())
        #expect(sent.map(text) == [#"{"message_id":"m-4","result":{"id":"l-3"}}"#])
        #expect(ledger.delivered == kept?.delivered)
        #expect(ledger.waiting["a"]?.map(\.text) == ["two", "three"])
    }
    
    @Test("letters whose taker left are back in the file, and nothing is answered")
    func cancellationIsKept() throws {
        // Given
        var sut = try host()
        _ = try sut.take(line: message("m-1", #"{"send": {"to": "a", "text": "one"}}"#))
        let before = try file.read()
        _ = try sut.take(line: message("m-2", #"{"take": {"name": "a"}}"#))
        let between = try file.read()
        
        // When
        let lines = try sut.take(line: Data(#"{"kind": "service.message_cancelled", "message_id": "m-2"}"#.utf8))
        
        // Then
        #expect(lines.isEmpty)
        #expect(between?.waiting.isEmpty == true)
        #expect(try file.read() == before)
    }
    
    @Test("where the file cannot be written nothing is answered, for a send, a take or a cancellation", arguments: [
        #""kind": "service.message", "message_id": "m-3", "payload": {"send": {"to": "a", "text": "t"}}"#,
        #""kind": "service.message", "message_id": "m-3", "payload": {"take": {"name": "b"}}"#,
        #""kind": "service.message_cancelled", "message_id": "m-2""#
    ])
    func unwritableFileStops(frame: String) throws {
        // Given
        var sut = try host()
        _ = try sut.take(line: message("m-0", #"{"send": {"to": "b", "text": "left"}}"#))
        _ = try sut.take(line: message("m-1", #"{"send": {"to": "a", "text": "taken"}}"#))
        _ = try sut.take(line: message("m-2", #"{"take": {"name": "a"}}"#))
        try FileManager.default.removeItem(at: directory.url)
        
        // When
        let result = Result {
            try sut.take(line: Data(#"{\#(frame), "envelope": {"principal": "p", "run_id": "", "origin": {"kind": "rpc"}}}"#.utf8))
        }
        
        // Then
        #expect(throws: ReplacedFileError.self) { try result.get() }
    }
    
    @Test("a service does not start on a file that does not read, and leaves it as it is")
    func unreadableFileStops() throws {
        // Given
        let path = directory.path("mailbox.json")
        try Data("not a ledger".utf8).write(to: URL(fileURLWithPath: path))
        
        // When
        let sut = Result { try MailboxService(file: file) }
        
        // Then
        #expect(throws: ReplacedFileError.self) { try sut.get() }
        #expect(try String(contentsOfFile: path, encoding: .utf8) == "not a ledger")
    }
    
    @Test("the letters of a take are 9,300 units of JSON at most, and it says how many still wait")
    func takeIsLimited() throws {
        // Given
        var sut = try host()
        for number in 1...200 {
            _ = try sut.take(line: message("m-\(number)", #"{"send": {"to": "a", "text": "\\\"한\\n"}}"#))
        }
        
        // When
        let lines = try sut.take(line: message("t", #"{"take": {"name": "a"}}"#))
        
        // Then
        let line = try #require(lines.first.map(text))
        let start = try #require(line.range(of: "[")).upperBound
        let end = try #require(line.range(of: "]")).lowerBound
        let letters = line[start..<end]
        let count = letters.components(separatedBy: #""id""#).count - 1
        let size = letters.utf16.count + 1
        #expect(size <= 9_300 && size + size / count > 9_300)
        #expect(line.hasSuffix(#"],"remaining":\#(200 - count)}}"#))
    }
    
    @Test("a letter that is too long is answered with an error that says what to do")
    func longLetterIsRefused() throws {
        // Given
        var sut = try host()
        let long = String(repeating: "a", count: 8_001)
        
        // When
        let lines = try sut.take(line: message("m-1", #"{"send": {"to": "a", "text": "\#(long)"}}"#))
        
        // Then
        #expect(lines.map(text) == [
            #"{"message_id":"m-1","error":{"message":"a letter's text is at most 8000 UTF-16 units, "#
                + #"and this one is 8001: keep what is long in a file and send its path"}}"#
        ])
    }
    
    @Test("the schema forge is given names the payloads that are taken")
    func schemaNamesPayloads() throws {
        // Given
        let sut = ServiceSchema.text
        
        // When
        let schema = try JSONSerialization.jsonObject(with: Data(sut.utf8)) as? [String: Any]
        
        // Then
        let actions = try #require(schema?["actions"] as? [[String: Any]])
        #expect(actions.compactMap { action in action["kind"] as? String } == ["send", "take", "list"])
    }
    
    // MARK: - Public
    // MARK: - Private
    private func host() throws -> ServiceHost<MailboxService> {
        ServiceHost(try MailboxService(file: file) { Date(timeIntervalSince1970: 60) })
    }
    
    private func message(_ id: String, _ payload: String, run: String? = "r-1") -> Data {
        let envelope = run.map { run in
            #"{"principal": "p", "run_id": "\#(run)", "root_id": "r-0", "origin": {"kind": "workflow", "id": "r-0"}, "id": "n-1"}"#
        } ?? #"{"principal": "p", "run_id": "", "origin": {"kind": "rpc"}}"#
        let head = #""kind": "service.message", "service": "mailbox", "message_id": "\#(id)""#
        
        return Data(#"{\#(head), "envelope": \#(envelope), "payload": \#(payload)}"#.utf8)
    }
    
    private func text(_ line: Data) -> String {
        String(decoding: line, as: UTF8.self)
    }
}
