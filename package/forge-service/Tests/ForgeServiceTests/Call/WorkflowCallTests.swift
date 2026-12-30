//
//  WorkflowCallTests.swift
//  ForgeServiceTests
//
//  Created by JSilver on 12/31/26.
//

@testable import ForgeService
import Foundation
import Testing
import TestSupport

@Suite("WorkflowCall Tests")
struct WorkflowCallTests {
    // MARK: - Property
    private let directory: TemporaryDirectory
    
    // MARK: - Initializer
    init() throws {
        self.directory = try TemporaryDirectory()
    }
    
    // MARK: - Lifecycle
    // MARK: - Test
    @Test("what the run answered is read from what forge prints")
    func answersWithTheOutput() throws {
        // Given
        let sut = try call(to: #"""
            echo '{"result":{"run_id":"wf-1","status":"streaming"}}'
            echo '{"kind":"workflow.event","event":"step.started"}'
            echo '{"kind":"workflow.result","result":{"status":"ok","output":{"said":"'"$*"'"}}}'
            """#)
        
        // When
        let output = try sut(as: [String: String].self)
        
        // Then
        #expect(output == ["said": "workflow dispatch --stream -- tool:main.yaml"])
    }
    
    @Test("whatever keeps the run from answering is told as the reason", arguments: [
        ("echo 'no such workflow' >&2; exit 5", "no such workflow"),
        (#"echo '{"kind":"workflow.result","result":{"status":"failed","error":{"message":"gave up"}}}'"#, "gave up")
    ])
    func failsWithTheReason(script: String, reason: String) throws {
        // Given
        let sut = try call(to: script)
        
        // When
        let answering = { try sut(as: [String: String].self) }
        
        // Then
        #expect(throws: WorkflowCallFailed(reason: reason)) { try answering() }
    }
    
    @Test("an answer of another form is a failure as well", arguments: ["echo nothing", "echo '{}'", "true"])
    func failsWhereTheAnswerIsAnother(script: String) throws {
        // Given
        let sut = try call(to: script)
        
        // When
        let answering = { try sut(as: [String: String].self) }
        
        // Then
        #expect(throws: WorkflowCallFailed.self) { try answering() }
    }
    
    @Test("a run that does not end in time is left to go on")
    func leavesARunThatTakesLong() throws {
        // Given
        let sut = try call(to: "exec sleep 60", patience: 1)
        
        // When
        let answering = { try sut(as: [String: String].self) }
        
        // Then
        #expect(throws: WorkflowCallFailed(reason: "tool:main.yaml had not ended after 1 seconds, and goes on")) {
            try answering()
        }
    }
    
    // MARK: - Public
    // MARK: - Private
    /// A call that goes to a script in place of forge.
    private func call(to script: String, patience: Int = 30) throws -> WorkflowCall {
        let forge = directory.path("forge")
        
        try Data("#!/bin/sh\n\(script)\n".utf8).write(to: URL(fileURLWithPath: forge))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: forge)
        
        return WorkflowCall(
            of: "tool:main.yaml",
            patience: patience,
            by: ForgeExecutable(environment: ["FORGE_BIN": forge])
        )
    }
}
