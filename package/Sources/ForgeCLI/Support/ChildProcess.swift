//
//  ChildProcess.swift
//  ForgeCLI
//
//  Created by JSilver on 12/9/26.
//

import Foundation

// A command run in this process's group, so a terminal it reads from is its
// own as much as this process's. A command that does not start ends this
// process, like every failure of a client command.
struct ChildProcess {
    // MARK: - Property
    let pid: pid_t
    
    // MARK: - Initializer
    init(_ command: [String]) {
        var attributes: posix_spawnattr_t?
        var defaults = sigset_t()
        var mask = sigset_t()
        
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        
        // The relay ignores the signals it catches, and an ignored signal stays
        // ignored across exec; the command gets every one back as default.
        sigemptyset(&defaults)
        for signal in SignalRelay.caught {
            sigaddset(&defaults, signal)
        }
        posix_spawnattr_setsigdefault(&attributes, &defaults)
        
        // A child inherits the signal mask of the thread that spawns it, and
        // the worker threads an async command runs on block signals.
        sigemptyset(&mask)
        posix_spawnattr_setsigmask(&attributes, &mask)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK))
        
        let arguments: [UnsafeMutablePointer<CChar>?] = command.map { argument in strdup(argument) } + [nil]
        
        defer {
            for argument in arguments {
                free(argument)
            }
        }
        
        var pid: pid_t = 0
        let result = posix_spawnp(&pid, command[0], nil, &attributes, arguments, environ)
        
        guard result == 0 else {
            die("cannot run '\(command[0])': \(String(cString: strerror(result)))", code: 127)
        }
        
        self.pid = pid
    }
    
    // MARK: - Public
    // The command's exit status, or 128 plus the signal that ended it.
    func wait() -> Int32 {
        var status: Int32 = 0
        
        while waitpid(pid, &status, 0) < 0 {
            guard errno == EINTR else { return 125 }
        }
        
        let signal = status & 0x7f
        
        return signal == 0 ? (status >> 8) & 0xff : 128 + signal
    }
    
    // MARK: - Private
}
