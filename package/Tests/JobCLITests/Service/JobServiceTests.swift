//
//  JobServiceTests.swift
//  JobCLITests
//
//  Created by JSilver on 12/28/26.
//

@testable import ForgeService
import Foundation
import Job
@testable import JobCLI
import Testing
import TestSupport

@Suite("JobService Tests")
struct JobServiceTests {
    // MARK: - Property
    private let directory: TemporaryDirectory
    private let files: ReplacedFileDirectory<Ticket>
    
    // MARK: - Initializer
    init() throws {
        self.directory = try TemporaryDirectory()
        self.files = try ReplacedFileDirectory(path: directory.path("job"), name: "job")
    }
    
    // MARK: - Lifecycle
    // MARK: - Test
    @Test("a ticket is made, written on and shown, and is stamped with the principal and the run")
    func answersAreData() throws {
        // Given
        var sut = try host()
        
        // When
        let made = try sut.take(line: message(#"{"create": {"id": "a", "title": "t", "refs": ["r"], "plan": ["x"]}}"#, run: ""))
        let updated = try sut.take(line: message(#"{"update": {"id": "A", "note": "한", "status": "doing"}}"#, run: "r-1"))
        let shown = try sut.take(line: message(#"{"show": {"id": "a"}}"#, run: "r-1"))
        
        // Then
        #expect(made.map(text) == [#"{"message_id":"m","result":{"id":"a"}}"#])
        #expect(updated.map(text) == [#"{"message_id":"m","result":{"id":"a","status":"doing"}}"#])
        #expect(shown.map(text) == [
            #"{"message_id":"m","result":{"active":[],"children":[],"job":{"brief":"","#
                + #""comments":[{"by":{"principal":"p","run":"r-1"},"note":"한","ts":"1970-01-01T00:01:00Z"}],"#
                + #""created_at":"1970-01-01T00:01:00Z","created_by":{"principal":"p"},"id":"a","#
                + #""plan":[{"desc":"x","id":1}],"refs":[{"ref":"r"}],"#
                + #""runs":[{"attached_at":"1970-01-01T00:01:00Z","run":"r-1"}],"status":"doing","title":"t","#
                + #""updated_at":"1970-01-01T00:01:00Z","updated_by":{"principal":"p","run":"r-1"}}}}"#
        ])
    }
    
    @Test("a service that starts again has the tickets as they were, and names the files that do not read")
    func resumes() throws {
        // Given
        var before = try host()
        _ = try before.take(line: message(#"{"create": {"id": "a", "title": "t"}}"#, run: ""))
        _ = try before.take(line: message(#"{"create": {"id": "gone", "title": "t"}}"#, run: ""))
        _ = try before.take(line: message(#"{"delete": {"id": "gone"}}"#, run: ""))
        try "{}".write(toFile: directory.path("job/broken.json"), atomically: true, encoding: .utf8)
        try FileManager.default.copyItem(atPath: directory.path("job/a.json"), toPath: directory.path("job/b.json"))
        
        // When
        var sut = try host()
        let listed = try sut.take(line: message(#"{"list": {}}"#, run: ""))
        let taken = try sut.take(line: message(#"{"create": {"id": "broken", "title": "t"}}"#, run: ""))
        
        // Then
        #expect(listed.map(text) == [
            #"{"message_id":"m","result":{"jobs":[{"active":[],"id":"a","title":"t","updated_at":"1970-01-01T00:01:00Z"}],"#
                + #""unreadable":["b","broken"]}}"#
        ])
        #expect(taken.map(text) == [
            #"{"message_id":"m","error":{"message":"there is a job 'broken' already"}}"#
        ])
    }
    
    @Test("how a run ended is in the file before anyone asks")
    func keepsTheEnd() throws {
        // Given
        var sut = try JobService(files: files)
        let sender = Sender(principal: "p", runID: "r-1", rootID: nil, origin: Origin(kind: "rpc", id: nil))
        _ = try sut.take(.create(TicketDraft(id: TicketID("a"), title: "t")), as: "m", from: sender)
        _ = try sut.take(.update(TicketChange(id: try #require(TicketID("a")))), as: "m", from: sender)
        
        // When
        try sut.settle([Run(id: "r-1", end: nil)])
        let going = try files.read().values["a"]
        try sut.end(Run(id: "r-1", end: Run.End(date: Date(timeIntervalSince1970: 3), failure: nil)))
        let ended = try files.read().values["a"]
        
        // Then
        #expect(going?.runs.map(\.result) == [nil])
        #expect(ended?.runs.map(\.result) == [.ok])
        #expect(ended?.runs[0].endedAt == Date(timeIntervalSince1970: 3))
    }
    
    @Test("the schema forge is given names the payloads that are taken")
    func schemaNamesPayloads() throws {
        // Given
        let sut = ServiceSchema.text
        
        // When
        let schema = try JSONSerialization.jsonObject(with: Data(sut.utf8)) as? [String: Any]
        
        // Then
        let actions = try #require(schema?["actions"] as? [[String: Any]])
        #expect(actions.compactMap { action in action["kind"] as? String } == ["create", "show", "list", "update", "delete"])
    }
    
    // MARK: - Public
    // MARK: - Private
    private func host() throws -> ServiceHost<JobService> {
        ServiceHost(try JobService(files: files) { Date(timeIntervalSince1970: 60) })
    }
    
    private func message(_ payload: String, run: String) -> Data {
        let envelope = #"{"principal": "p", "run_id": "\#(run)", "origin": {"kind": "rpc"}}"#
        let head = #""kind": "service.message", "service": "job", "message_id": "m""#
        
        return Data(#"{\#(head), "envelope": \#(envelope), "payload": \#(payload)}"#.utf8)
    }
    
    private func text(_ line: Data) -> String {
        String(decoding: line, as: UTF8.self)
    }
}
