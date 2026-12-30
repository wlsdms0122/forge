//
//  ChildProcess.swift
//  Forge
//
//  Created by JSilver on 12/27/26.
//

import Darwin
import Foundation

/// A program started with its words handed over byte for byte, in a process
/// group of its own and with no descriptor but its standard three.
final class ChildProcess: @unchecked Sendable {
    // MARK: - Property
    let processIdentifier: pid_t
    
    private let lock = NSLock()
    private var hasEnded = false
    
    var isRunning: Bool { lock.withLock { !hasEnded } }
    
    // MARK: - Initializer
    /// The first word names the program: by a path where it holds a slash,
    /// under `cwd` unless it is absolute, and otherwise on the PATH of
    /// `environment`. It reads an end at once where no input is given.
    init(
        command: [String],
        cwd: String?,
        environment: [String: String],
        standardInput: Int32?,
        standardOutput: Int32,
        standardError: Int32
    ) throws(ChildProcessUnstarted) {
        guard let name = command.first, !name.isEmpty else {
            throw ChildProcessUnstarted("the command is empty")
        }
        
        let variables = environment.map { name, value in "\(name)=\(value)" }
        
        guard !(command + variables + [cwd ?? ""]).contains(where: { text in text.utf8.contains(0) }) else {
            throw ChildProcessUnstarted("a null character is no part of a word, a variable or a path")
        }
        
        if let cwd, !Self.isDirectory(cwd) {
            throw ChildProcessUnstarted("there is no folder at '\(cwd)' to run in")
        }
        
        let file = try Self.file(of: name, cwd: cwd, searching: environment["PATH"])
        
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        
        defer { posix_spawn_file_actions_destroy(&actions) }
        
        if let standardInput {
            posix_spawn_file_actions_adddup2(&actions, standardInput, STDIN_FILENO)
        } else {
            posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
        }
        
        posix_spawn_file_actions_adddup2(&actions, standardOutput, STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&actions, standardError, STDERR_FILENO)
        
        if let cwd { posix_spawn_file_actions_addchdir_np(&actions, cwd) }
        
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        
        defer { posix_spawnattr_destroy(&attributes) }
        
        // What the daemon ignores or blocks would stay so in the program.
        var defaults = sigset_t()
        sigfillset(&defaults)
        posix_spawnattr_setsigdefault(&attributes, &defaults)
        
        var mask = sigset_t()
        sigemptyset(&mask)
        posix_spawnattr_setsigmask(&attributes, &mask)
        posix_spawnattr_setpgroup(&attributes, 0)
        posix_spawnattr_setflags(
            &attributes,
            Int16(POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT)
        )
        
        var identifier: pid_t = 0
        var code = Self.spawn(&identifier, file, command, variables, &actions, &attributes)
        
        // A script that names no interpreter is the shell's, as `execvp` has it.
        if code == ENOEXEC {
            let script = ["sh", file] + command.dropFirst()
            code = Self.spawn(&identifier, "/bin/sh", script, variables, &actions, &attributes)
        }
        
        guard code == 0 else { throw ChildProcessUnstarted(String(cString: strerror(code))) }
        
        self.processIdentifier = identifier
    }
    
    // MARK: - Public
    /// Calls `handle` once the process has ended, with its status, or with 128
    /// and the number of the signal that ended it. To be asked once.
    func onExit(_ handle: @escaping @Sendable (Int32) -> Void) {
        let source = DispatchSource.makeProcessSource(
            identifier: processIdentifier,
            eventMask: .exit,
            queue: DispatchQueue(label: "forge.child-process")
        )
        
        source.setEventHandler { [self] in
            source.cancel()
            
            var status: Int32 = 0
            
            // Its pid goes to another process once it is reaped, and nobody is
            // told by then that this one still runs.
            lock.withLock {
                while waitpid(processIdentifier, &status, 0) < 0, errno == EINTR {}
                
                hasEnded = true
            }
            
            let signal = status & 0x7f
            
            handle(signal == 0 ? (status >> 8) & 0xff : 128 + signal)
        }
        source.resume()
    }
    
    // MARK: - Private
    private static func file(
        of name: String,
        cwd: String?,
        searching path: String?
    ) throws(ChildProcessUnstarted) -> String {
        if name.contains("/") {
            let file = Self.path(name, under: cwd)
            
            guard isExecutable(file) else { throw ChildProcessUnstarted("no executable file is there") }
            
            return file
        }
        
        let folders = (path ?? "/usr/bin:/bin").split(separator: ":", omittingEmptySubsequences: false)
        
        for folder in folders {
            let file = Self.path(folder.isEmpty ? "./\(name)" : "\(folder)/\(name)", under: cwd)
            
            if isExecutable(file) { return file }
        }
        
        throw ChildProcessUnstarted("no folder of PATH has it")
    }
    
    /// The path as the system would read it from `cwd`: `..` after a link is
    /// where the link leads.
    private static func path(_ path: String, under cwd: String?) -> String {
        guard !path.hasPrefix("/"), let cwd else { return path }
        
        return "\(cwd)/\(path)"
    }
    
    private static func isExecutable(_ file: String) -> Bool {
        !isDirectory(file) && access(file, X_OK) == 0
    }
    
    private static func isDirectory(_ path: String) -> Bool {
        var status = stat()
        
        return stat(path, &status) == 0 && status.st_mode & S_IFMT == S_IFDIR
    }
    
    private static func spawn(
        _ identifier: inout pid_t,
        _ file: String,
        _ words: [String],
        _ variables: [String],
        _ actions: inout posix_spawn_file_actions_t?,
        _ attributes: inout posix_spawnattr_t?
    ) -> Int32 {
        var arguments = words.map { word in strdup(word) } + [nil]
        var environment = variables.map { variable in strdup(variable) } + [nil]
        
        defer { (arguments + environment).forEach { text in free(text) } }
        
        return posix_spawn(&identifier, file, &actions, &attributes, &arguments, &environment)
    }
}
