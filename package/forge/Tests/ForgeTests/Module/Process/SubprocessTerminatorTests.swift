//
//  SubprocessTerminatorTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("SubprocessTerminator Tests")
struct SubprocessTerminatorTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("a running process is ended with SIGTERM, which it may answer in its own way")
    func runningProcessIsEndedWithSIGTERM() async throws {
        // Given
        let sut = SubprocessTerminator()
        let script = "trap 'echo ended; exit 3' TERM; echo ready; while :; do sleep 0.05; done"
        
        // When
        let result = try await Subprocess.run(
            executable: "/bin/sh",
            arguments: ["-c", script],
            cwd: nil,
            environment: nil,
            terminator: sut,
            onStdoutLine: { _, _ in sut.terminate() }
        )
        
        // Then
        #expect(result.stdout == "ready\nended\n")
        #expect(result.exitCode == 3)
    }
    
    @Test("a process asked to end before it started ends as it starts")
    func processAskedBeforeItStartsEnds() async throws {
        // Given
        let sut = SubprocessTerminator()
        
        sut.terminate()
        
        // When
        let result = try await Subprocess.run(
            executable: "/bin/sleep",
            arguments: ["60"],
            cwd: nil,
            environment: nil,
            terminator: sut
        )
        
        // Then
        #expect(result.exitCode == 128 + SIGTERM)
    }
    
    @Test("a stdin kept open has no end for the process to read")
    func stdinKeptOpenHasNoEnd() async throws {
        // Given
        let sut = SubprocessTerminator()
        
        // When
        let result = try await Subprocess.run(
            executable: "/bin/sh",
            arguments: ["-c", "read -r line; echo \"$line\"; cat; echo closed"],
            cwd: nil,
            environment: nil,
            stdin: "asked\n",
            keepsStdinOpen: true,
            terminator: sut,
            onStdoutLine: { _, _ in
                Task {
                    try? await Task.sleep(for: .milliseconds(300))
                    
                    sut.terminate()
                }
            }
        )
        
        // Then
        #expect(result.stdout == "asked\n")
    }
    
    // MARK: - Public
    // MARK: - Private
}
