//
//  AsyncSignalWaiter.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

final class AsyncSignalWaiter: @unchecked Sendable {
    // MARK: - Property
    private let lock = NSLock()
    
    private var continuation: CheckedContinuation<Void, Never>?
    private var fired = false
    private var sources: [DispatchSourceSignal] = []
    
    // MARK: - Initializer
    // The signals are taken from here on, waited for or not.
    init(_ signals: [Int32] = [SIGINT, SIGTERM]) {
        installHandlers(signals)
    }

    // MARK: - Public
    func wait() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            lock.lock()

            guard !fired else {
                lock.unlock()
                continuation.resume()

                return
            }

            self.continuation = continuation
            lock.unlock()
        }
    }

    // MARK: - Private
    private func installHandlers(_ signals: [Int32]) {
        signal(SIGPIPE, SIG_IGN)

        for signalNumber in signals {
            signal(signalNumber, SIG_IGN)
            
            let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .global())
            source.setEventHandler { [weak self] in self?.fire() }
            source.resume()
            
            lock.lock()
            sources.append(source)
            lock.unlock()
        }
    }
    
    private func fire() {
        lock.lock()
        
        guard !fired else {
            lock.unlock()
            
            return
        }
        
        fired = true
        
        let continuation = continuation
        self.continuation = nil
        
        let toCancel = sources
        sources.removeAll()
        
        lock.unlock()
        
        continuation?.resume()
        
        for source in toCancel { source.cancel() }
    }
}
