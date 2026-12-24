//
//  ShellExecutorTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/9/26.
//

@testable import Forge
import Foundation
import Testing
import Warp

@Suite("ShellExecutor Tests")
struct ShellExecutorTests {
    // MARK: - Property
    private let sut = ShellExecutor()
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("runs a process and returns its exit code and stdout")
    func runReturnsExitAndStdoutOnSuccess() async throws {
        // Given
        
        // When
        let output = try await sut.run(
            executable: "/bin/echo",
            arguments: ["hello"],
            cwd: nil,
            environment: [:],
            stdin: nil,
            stepID: nil
        )
        
        // Then
        #expect(output.exitCode == 0)
        #expect(output.stdout == "hello\n")
    }
    
    @Test("env is overlaid on top of the baseline")
    func environmentOverridesBaseline() async throws {
        // Given
        
        // When
        let output = try await sut.run(
            executable: "/bin/sh",
            arguments: ["-c", "printf %s \"$LIVE_SEAM_PROBE\""],
            cwd: nil,
            environment: ["LIVE_SEAM_PROBE": "seam-value"],
            stdin: nil,
            stepID: nil
        )
        
        // Then
        #expect(output.stdout == "seam-value")
    }
    
    @Test("nonzero exit is returned as-is, without judgment, judging is the action's job")
    func runReportsNonzeroExitCode() async throws {
        // Given
        
        // When
        let output = try await sut.run(
            executable: "/bin/sh",
            arguments: ["-c", "echo oops >&2; exit 3"],
            cwd: nil,
            environment: [:],
            stdin: nil,
            stepID: nil
        )
        
        // Then
        #expect(output.exitCode == 3)
        #expect(output.stderr.contains("oops"))
    }
    
    @Test(
        "a command that cannot be started exits 127, however it is spelled",
        arguments: ["/x/nope", "x/nope", "forge-no-such-command", "/etc/hosts", "/usr"], ["a", "\u{AC00}"]
    )
    func unstartableCommandExits127(executable: String, argument: String) async throws {
        // Given
        
        // When
        let output = try await sut.run(
            executable: executable,
            arguments: [argument],
            cwd: nil,
            environment: [:],
            stdin: nil,
            stepID: nil
        )
        
        // Then
        #expect(output.exitCode == 127)
        #expect(output.stdout.isEmpty)
        #expect(output.stderr.contains(executable))
    }
    
    @Test("a command whose working directory is not there exits 127", arguments: ["echo", "/bin/echo"], ["a", "\u{AC00}"])
    func missingWorkingDirectoryExits127(executable: String, argument: String) async throws {
        // Given
        
        // When
        let output = try await sut.run(
            executable: executable,
            arguments: [argument],
            cwd: "/x/nope",
            environment: [:],
            stdin: nil,
            stepID: nil
        )
        
        // Then
        #expect(output.exitCode == 127)
        #expect(output.stderr.contains("nope"))
    }
    
    @Test("task cancellation kills the process, the seam's cancellation contract")
    func cancellationKillsProcess() async throws {
        // Given
        let sut = self.sut
        let started = ContinuousClock.now
        let task = Task {
            try await sut.run(
                executable: "/bin/sleep",
                arguments: ["10"],
                cwd: nil,
                environment: [:],
                stdin: nil,
                stepID: nil
            )
        }
        
        // When
        try await Task.sleep(for: .milliseconds(200))
        task.cancel()
        
        let result = await task.result
        
        // Then
        // The essence of the contract is "the process dies and we return quickly", the kill
        // may surface as a throw (cancelled before spawn) or as a signal-terminated nonzero exit.
        let elapsed = ContinuousClock.now - started
        let survivedWithZeroExit = (try? result.get())?.exitCode == 0
        
        #expect(!survivedWithZeroExit, "a cancelled process must not survive to completion")
        #expect(elapsed < .seconds(8), "after cancellation, must return quickly without waiting for process exit")
    }
    
    // MARK: - Public
    // MARK: - Private
}
