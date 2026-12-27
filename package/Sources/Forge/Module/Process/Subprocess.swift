//
//  Subprocess.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

enum Subprocess {
    typealias StdoutLineHandler = @Sendable (_ line: Data, _ at: Date) -> Void
    
    // MARK: - Property
    static let terminationGraceSeconds: Double = 5
    
    // MARK: - Initializer
    // MARK: - Public
    /// A command that cannot be started is a command that exited 127, whichever
    /// way it would have been started. A command that reads on after `stdin`
    /// keeps it open to its end, which is then the terminator's to bring.
    static func run(
        executable: String,
        arguments: [String],
        cwd: String?,
        environment: [String: String]?,
        stdin: String? = nil,
        keepsStdinOpen: Bool = false,
        terminator: SubprocessTerminator? = nil,
        onStdoutLine: StdoutLineHandler? = nil
    ) async throws -> SubprocessResult {
        let splitter: LineSplitter? = onStdoutLine.map { handler in
            LineSplitter(handler: handler)
        }
        let outputReader = try PipeReader { data in splitter?.feed(data, at: Date()) }
        let errorReader = try PipeReader()
        let input = stdin.map { _ in Pipe() }
        let spawnGuard = SpawnGuard()
        
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<SubprocessResult, any Error>) in
                if Task.isCancelled {
                    outputReader.finish()
                    errorReader.finish()
                    continuation.resume(throwing: CancellationError())
                    
                    return
                }
                
                let process: ChildProcess
                
                do {
                    process = try ChildProcess(
                        command: [executable] + arguments,
                        cwd: cwd,
                        environment: ProcessInfo.processInfo.environment
                            .merging(environment ?? [:]) { _, override in override },
                        standardInput: input?.fileHandleForReading.fileDescriptor,
                        standardOutput: outputReader.writingHandle.fileDescriptor,
                        standardError: errorReader.writingHandle.fileDescriptor
                    )
                } catch {
                    outputReader.finish()
                    errorReader.finish()
                    continuation.resume(
                        returning: SubprocessResult(
                            exitCode: 127,
                            stdoutData: Data(),
                            stderr: "forge: cannot start '\(executable)': \(error)\n"
                        )
                    )
                    
                    return
                }
                
                process.onExit { exitCode in
                    let stdoutData = outputReader.finish()
                    splitter?.flushRemainder(at: Date())
                    
                    let stderrData = errorReader.finish()
                    
                    if keepsStdinOpen { try? input?.fileHandleForWriting.close() }
                    
                    continuation.resume(
                        returning: SubprocessResult(
                            exitCode: exitCode,
                            stdoutData: stdoutData,
                            stderr: String(decoding: stderrData, as: UTF8.self)
                        )
                    )
                }
                
                // The parent's copy can only close after the child inherited it, and closing it is what brings EOF.
                outputReader.closeWriteEnd()
                errorReader.closeWriteEnd()
                try? input?.fileHandleForReading.close()
                
                if spawnGuard.start(process) { Self.escalateTerminate(process) }
                
                terminator?.attach(process)
                
                if let input, let stdin {
                    Thread.detachNewThread {
                        let handle = input.fileHandleForWriting
                        
                        do {
                            try handle.write(contentsOf: Data(stdin.utf8))
                        } catch {
                            // A child that exits without reading stdin gives EPIPE here. That is a
                            // normal race, and the child's own exit code and stderr already tell
                            // the story, and there is nothing this thread could add.
                        }
                        
                        if !keepsStdinOpen { try? handle.close() }
                    }
                }
            }
        } onCancel: {
            if let process = spawnGuard.cancel() { Self.escalateTerminate(process) }
        }
    }
    
    static func escalateTerminate(_ process: ChildProcess) {
        guard process.isRunning, let target = Self.signalTarget(pid: process.processIdentifier) else { return }
        
        kill(target, SIGTERM)
        
        Task {
            try? await Task.sleep(for: .seconds(terminationGraceSeconds))
            
            // The group outlives the process that led it, and is not found
            // by that process's pid any more.
            if target < 0 || process.isRunning { kill(target, SIGKILL) }
        }
    }
    
    static func signalTree(pid: pid_t, signal: Int32) {
        guard let target = signalTarget(pid: pid) else { return }
        
        kill(target, signal)
    }
    
    // MARK: - Private
    /// What `kill` takes to reach a process and its descendants: its group,
    /// negated, or the process alone where it shares the daemon's group.
    private static func signalTarget(pid: pid_t) -> pid_t? {
        guard pid > 1 else { return nil }
        
        let group = getpgid(pid)
        
        return group > 1 && group != getpgid(0) ? -group : pid
    }
}
