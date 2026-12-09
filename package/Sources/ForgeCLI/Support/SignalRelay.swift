//
//  SignalRelay.swift
//  ForgeCLI
//
//  Created by JSilver on 12/9/26.
//

import Foundation

// What a command that runs a child does with a signal meant to stop it. A
// termination signal goes on to the child, and the command ends once the child
// exits. An interrupt or a quit is not passed on: a terminal sends it to the
// whole foreground group, the child included, and a second one would read as
// a second Ctrl-C or Ctrl-\.
final class SignalRelay: @unchecked Sendable {
    // MARK: - Property
    static let caught: [Int32] = [SIGINT, SIGTERM, SIGHUP, SIGQUIT]
    static let forwarded: Set<Int32> = [SIGTERM, SIGHUP]
    
    private let lock = NSLock()
    private var sources: [any DispatchSourceSignal] = []
    private var child: pid_t?
    private var pending: Int32?
    
    // MARK: - Initializer
    init() {
        for signal in Self.caught {
            Foundation.signal(signal, SIG_IGN)
            
            let source = DispatchSource.makeSignalSource(signal: signal, queue: .global())
            
            source.setEventHandler { [weak self] in
                guard let self else { return }
                
                self.relay(signal)
            }
            source.resume()
            sources.append(source)
        }
    }
    
    // MARK: - Public
    // A signal that came before the child did goes to it now.
    func running(_ pid: pid_t) {
        let signal: Int32? = lock.withLock {
            child = pid
            
            return pending
        }
        
        if let signal { kill(pid, signal) }
    }
    
    // MARK: - Private
    private func relay(_ signal: Int32) {
        guard Self.forwarded.contains(signal) else { return }
        
        let target: pid_t? = lock.withLock {
            guard let child else {
                if pending == nil { pending = signal }
                
                return nil
            }
            
            return child
        }
        
        if let target { kill(target, signal) }
    }
    
    deinit {
        for source in sources {
            source.cancel()
        }
    }
}
