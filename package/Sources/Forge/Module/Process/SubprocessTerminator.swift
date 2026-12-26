//
//  SubprocessTerminator.swift
//  Forge
//
//  Created by JSilver on 12/24/26.
//

import Foundation

/// Ends a running process for whoever knows, before the process does, that
/// its work is over. The process's own exit is still what ends the run.
final class SubprocessTerminator: @unchecked Sendable {
    // MARK: - Property
    private let lock = NSLock()
    private var process: ChildProcess?
    private var isAsked = false
    
    // MARK: - Initializer
    // MARK: - Public
    /// Sends SIGTERM, and nothing stronger after it, to the process and what
    /// it started: now, or as the process starts.
    func terminate() {
        let process = lock.withLock {
            isAsked = true
            
            return self.process
        }
        
        if let process { signal(process) }
    }
    
    /// The process started.
    func attach(_ process: ChildProcess) {
        let isAsked = lock.withLock {
            self.process = process
            
            return self.isAsked
        }
        
        if isAsked { signal(process) }
    }
    
    // MARK: - Private
    private func signal(_ process: ChildProcess) {
        guard process.isRunning else { return }
        
        Subprocess.signalTree(pid: process.processIdentifier, signal: SIGTERM)
    }
}
