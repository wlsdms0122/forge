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
        args: [String],
        cwd: String?,
        envExtra: [String: String]?,
        stdin: String? = nil,
        keepsStdinOpen: Bool = false,
        terminator: SubprocessTerminator? = nil,
        onStdoutLine: StdoutLineHandler? = nil
    ) async throws -> SubprocessResult {
        // A name without a slash is looked up on PATH as the command starts.
        let file = executable.contains("/") ? Self.fileURL(of: executable, cwd: cwd) : nil
        
        if let file, !Self.isExecutable(file) {
            return Self.unstarted(executable, reason: "no executable file is there")
        }
        
        let process = Process()
        let outSplitter: LineSplitter? = onStdoutLine.map { handler in
            LineSplitter(handler: handler)
        }
        let outReader = try PipeReader { data in outSplitter?.feed(data, at: Date()) }
        let errReader = try PipeReader()
        process.standardOutput = outReader.writingHandle
        process.standardError = errReader.writingHandle
        
        let inPipe: Pipe? = (stdin != nil) ? Pipe() : nil
        
        if let inPipe { process.standardInput = inPipe }
        if let cwd { process.currentDirectoryURL = URL(fileURLWithPath: cwd) }
        
        var environment = ProcessInfo.processInfo.environment
        
        if let envExtra {
            for (key, value) in envExtra { environment[key] = value }
        }
        
        process.environment = environment
        
        let needsShellRoute = !executable.allSatisfy(\.isASCII)
            || args.contains(where: { argument in !argument.allSatisfy(\.isASCII) })
        
        if needsShellRoute {
            var prelude: [String] = []
            var words: [String] = []
            
            for (index, raw) in ([executable] + args).enumerated() {
                let (statement, word) = Self.shellEscapeForExec(raw, varName: "w\(index)")
                
                if let statement { prelude.append(statement) }
                
                words.append(word)
            }
            
            let script = (prelude + ["exec " + words.joined(separator: " ")])
                .joined(separator: "; ")
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", script]
        } else if let file {
            process.executableURL = file
            process.arguments = args
        } else {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = [executable] + args
        }
        
        let spawnGuard = SpawnGuard()
        
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<SubprocessResult, any Error>) in
                let state = ProcessRunState()
                
                process.terminationHandler = { process in
                    let stdoutData = outReader.finish()
                    outSplitter?.flushRemainder(at: Date())
                    
                    let stderrData = errReader.finish()
                    
                    if keepsStdinOpen { try? inPipe?.fileHandleForWriting.close() }
                    
                    state.complete(
                        .success(
                            SubprocessResult(
                                exitCode: process.terminationStatus,
                                stdoutData: stdoutData,
                                stderr: String(decoding: stderrData, as: UTF8.self)
                            )
                        ),
                        to: continuation
                    )
                }
                
                if Task.isCancelled {
                    outReader.finish()
                    errReader.finish()
                    state.complete(.failure(CancellationError()), to: continuation)
                    
                    return
                }
                
                do {
                    try process.run()
                } catch {
                    outReader.finish()
                    errReader.finish()
                    state.complete(
                        .success(Self.unstarted(executable, reason: error.localizedDescription)),
                        to: continuation
                    )
                    
                    return
                }
                
                // The parent's copy can only close after the child inherited it — closing is what brings EOF.
                outReader.closeWriteEnd()
                errReader.closeWriteEnd()
                
                if spawnGuard.markStarted() {
                    Self.escalateTerminate(process)
                }
                
                terminator?.attach(process)
                
                if let inPipe, let bytes = stdin?.data(using: .utf8) {
                    Thread.detachNewThread {
                        let handle = inPipe.fileHandleForWriting
                        
                        do {
                            try handle.write(contentsOf: bytes)
                        } catch {
                            // A child that exits without reading stdin gives EPIPE here. That is a
                            // normal race, and the child's own exit code and stderr already tell
                            // the story — there is nothing this thread could add.
                        }
                        
                        if !keepsStdinOpen { try? handle.close() }
                    }
                }
            }
        } onCancel: {
            if spawnGuard.markCancelled() {
                Self.escalateTerminate(process)
            }
        }
    }
    
    // MARK: - Private
    private static func fileURL(of executable: String, cwd: String?) -> URL {
        guard !executable.hasPrefix("/"), let cwd else { return URL(fileURLWithPath: executable) }
        
        return URL(fileURLWithPath: cwd, isDirectory: true)
            .appendingPathComponent(executable)
            .standardizedFileURL
    }
    
    private static func isExecutable(_ file: URL) -> Bool {
        var isDirectory: ObjCBool = false
        
        return FileManager.default.fileExists(atPath: file.path, isDirectory: &isDirectory)
            && !isDirectory.boolValue
            && FileManager.default.isExecutableFile(atPath: file.path)
    }
    
    private static func unstarted(_ executable: String, reason: String) -> SubprocessResult {
        SubprocessResult(
            exitCode: 127,
            stdoutData: Data(),
            stderr: "forge: cannot start '\(executable)': \(reason)\n"
        )
    }
}

extension Subprocess {
    static func escalateTerminate(_ process: Process) {
        guard process.isRunning, let target = Self.signalTarget(pid: process.processIdentifier) else { return }
        
        kill(target, SIGTERM)
        
        Task {
            try? await Task.sleep(for: .seconds(terminationGraceSeconds))
            
            // The group outlives the process that led it, and is not found
            // by that process's pid any more.
            if target < 0 || process.isRunning { kill(target, SIGKILL) }
        }
    }
    
    static func signalTree(pid: pid_t, sig: Int32) {
        guard let target = signalTarget(pid: pid) else { return }
        
        kill(target, sig)
    }
    
    /// What `kill` takes to reach a process and its descendants: its group,
    /// negated, or the process alone where it shares the daemon's group.
    private static func signalTarget(pid: pid_t) -> pid_t? {
        guard pid > 1 else { return nil }
        
        let group = getpgid(pid)
        
        return group > 1 && group != getpgid(0) ? -group : pid
    }
    
    static func shellEscapeForExec(
        _ text: String,
        varName: String
    ) -> (prelude: String?, word: String) {
        if text.isEmpty { return (nil, "''") }
        
        let safe: Set<Character> = Set(
            "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_./-=,:@+"
        )
        
        if text.allSatisfy({ character in safe.contains(character) }) { return (nil, text) }
        
        if text.allSatisfy({ character in character.isASCII }) && !text.contains("'") {
            return (nil, "'\(text)'")
        }
        
        let encoded = Data(text.utf8).base64EncodedString()
        let statement = "\(varName)=\"$(printf %s '\(encoded)' | base64 -d; printf X)\""
        let word = "\"${\(varName)%X}\""
        
        return (statement, word)
    }
}
