//
//  WatchingServiceHostTests.swift
//  ForgeServiceTests
//
//  Created by JSilver on 12/28/26.
//

@testable import ForgeService
import Foundation
import Testing
import TestSupport

@Suite("WatchingServiceHost Tests")
struct WatchingServiceHostTests {
    /// Answers what it was told of runs. A `quiet` tells of none.
    private struct Witness: RunWatching {
        enum Request: String, Decodable {
            case tell
            case quiet
        }
        
        // MARK: - Property
        static let name = "witness"
        static let schema = "{}"
        
        private var settled: [[Run]] = []
        
        // MARK: - Initializer
        // MARK: - Public
        mutating func take(_ request: Request, as call: String, from sender: Sender) throws -> [Reply] {
            [Reply(to: [call], result: ["settled": settled.map { runs in runs.map(\.id) }])]
        }
        
        mutating func cancel(_ call: String) throws -> [Reply] { [] }
        
        func tellsOfRuns(_ request: Request, to sender: Sender) -> Bool { request == .tell }
        
        mutating func settle(_ runs: [Run]) throws { settled.append(runs) }
        
        mutating func end(_ run: Run) throws {}
        
        // MARK: - Private
    }
    
    // MARK: - Property
    private let directory: TemporaryDirectory
    
    // MARK: - Initializer
    init() throws {
        self.directory = try TemporaryDirectory()
    }
    
    // MARK: - Lifecycle
    // MARK: - Test
    @Test("the runs are looked at anew before each request that is answered with them, and for no other")
    func settlesBeforeTheRequest() throws {
        // Given
        let forge = try standIn(#"{"id":"w","result":{"runs":[{"run_id":"r-1","state":"running"}]}}"#)
        var sut = WatchingServiceHost(Witness()) { try RunWatch(forge: forge) }
        
        // When
        let quiet = try sut.take([message("quiet")])
        let first = try sut.take([message("tell")])
        let second = try sut.take([message("tell")])
        
        // Then
        #expect(quiet.map(text) == [#"{"message_id":"m","result":{"settled":[]}}"#])
        #expect(first.map(text) == [#"{"message_id":"m","result":{"settled":[["r-1"]]}}"#])
        #expect(second.map(text) == [#"{"message_id":"m","result":{"settled":[["r-1"],["r-1"]]}}"#])
    }
    
    @Test("requests that came in together share a look at the runs, unless another is between them")
    func sharesALook() throws {
        // Given
        let forge = try standIn(#"{"id":"w","result":{"runs":[]}}"#)
        var looks = 0
        var sut = WatchingServiceHost(Witness()) {
            looks += 1
            
            return try RunWatch(forge: forge)
        }
        
        // When
        let answers = try sut.take(["tell", "tell", "quiet", "tell"].map(message))
        
        // Then
        #expect(answers.count == 4)
        #expect(looks == 2)
    }
    
    @Test("a request is not answered where forge does not say how the runs stand")
    func forgeLeft() throws {
        // Given
        let forge = try standIn(nil)
        var sut = WatchingServiceHost(Witness()) { try RunWatch(forge: forge) }
        
        // When
        let result = Result { try sut.take([message("tell")]) }
        
        // Then
        #expect(throws: ForgeLeft.self) { try result.get() }
    }
    
    @Test("a watch reads how each run stands, and then the ends alone")
    func watchReads() throws {
        // Given
        let failed = #"{"run_id":"r-2","state":"ended","ended_at":7,"status":"failed","error":{"type":"T","message":"m"}}"#
        let forge = try standIn(
            #"{"id":"w","result":{"runs":[{"run_id":"r-1","state":"cancelling"},{"run_id":"r-0","state":"ended","ended_at":5,"status":"ok"}]}}"#
                + #"\n{"kind":"workflow.run","run":{"run_id":"r-2","state":"running"}}\n{"kind":"workflow.run","run":\#(failed)}"#
        )
        
        // When
        let sut = try #require(try RunWatch(forge: forge))
        while sut.lines.receive() {}
        let ends = try sut.takeEnds()
        
        // Then
        #expect(sut.runs == [
            Run(id: "r-1", end: nil),
            Run(id: "r-0", end: Run.End(date: Date(timeIntervalSince1970: 5), failure: nil))
        ])
        #expect(ends == [
            Run(id: "r-2", end: Run.End(
                date: Date(timeIntervalSince1970: 7),
                failure: Run.Failure(type: "T", message: "m")
            ))
        ])
    }
    
    // MARK: - Public
    // MARK: - Private
    /// A `forge` that prints the lines and ends.
    private func standIn(_ lines: String?) throws -> ForgeExecutable {
        let path = directory.path("forge")
        
        try "#!/bin/sh\n\(lines.map { lines in "printf '\(lines)\\n'" } ?? "exit 5")\n"
            .write(toFile: path, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        
        return ForgeExecutable(environment: ["FORGE_BIN": path])
    }
    
    private func message(_ payload: String) -> Data {
        let envelope = #"{"principal": "p", "run_id": "", "origin": {"kind": "rpc"}}"#
        
        return Data(
            #"{"kind": "service.message", "message_id": "m", "envelope": \#(envelope), "payload": "\#(payload)"}"#.utf8
        )
    }
    
    private func text(_ line: Data) -> String {
        String(decoding: line, as: UTF8.self)
    }
}
