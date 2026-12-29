//
//  SubprocessCancelTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("SubprocessCancel Tests")
struct SubprocessCancelTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("cancellation before spawn does not leak a child")
    func cancelBeforeSpawnDoesNotLeakChild() async {
        // Given
        let task = Task<SubprocessResult, Error> {
            try await Subprocess.run(executable: "/bin/sleep", arguments: ["300"],
                cwd: nil, environment: nil)
        }
        
        // When
        task.cancel()
        let started = ContinuousClock.now
        _ = try? await task.value
        let elapsed = (ContinuousClock.now - started).milliseconds
        
        // Then
        #expect(elapsed < 120_000, "spawn-window cancellation was lost and the child slept the full 300s")
    }
    
    @Test("the termination signal is sent exactly once")
    func spawnGuardTerminatesExactlyOnce() throws {
        // Given
        let process = try ChildProcess(
            command: ["/usr/bin/true"],
            cwd: nil,
            environment: [:],
            standardInput: nil,
            standardOutput: STDOUT_FILENO,
            standardError: STDERR_FILENO
        )
        process.onExit { _ in }
        
        let startedFirst = SpawnGuard()
        let cancelledFirst = SpawnGuard()
        
        // When, Then
        #expect(!startedFirst.start(process), "start before cancel does not terminate")
        #expect(startedFirst.cancel() === process, "if already started, cancel terminates")
        #expect(cancelledFirst.cancel() == nil, "cancel before start does not terminate (flag only)")
        #expect(cancelledFirst.start(process), "if already cancelled, start terminates")
    }
    
    @Test("without cancellation, it runs to completion normally")
    func noCancelRunsNormally() async throws {
        // Given
        
        // When
        let result = try await Subprocess.run(executable: "/bin/echo", arguments: ["hi"],
            cwd: nil, environment: nil)
        
        // Then
        #expect(result.exitCode == 0)
        #expect(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "hi")
    }
    
    // MARK: - Public
    // MARK: - Private
}
