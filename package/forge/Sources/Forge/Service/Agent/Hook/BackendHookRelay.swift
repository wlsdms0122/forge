//
//  BackendHookRelay.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation

/// Where the hooks Forge hands a backend's process come back to. A backend
/// registers what answers the hooks of one process, and the process's hook
/// command reaches it through the daemon under the name the registration gave.
final class BackendHookRelay: @unchecked Sendable {
    typealias Answer = @Sendable (JSONValue) async -> BackendHookReply
    
    // MARK: - Property
    /// Hands `forge hook` the name of the process it runs in. A process whose
    /// tools nobody handles has none.
    static let environmentVariable = "FORGE_HOOK"
    
    // The forge a hook runs to come back.
    private let executable: String
    private let lock = NSLock()
    private var answers: [String: Answer] = [:]
    
    /// The command line a backend runs as its hook.
    var command: String {
        "\(shellWord(executable)) hook"
    }
    
    // MARK: - Initializer
    init(executable: String = SubprocessEnv.executable.path) {
        self.executable = executable
    }
    
    // MARK: - Public
    /// The name is what admits a hook to the answer, so no process is told another's.
    func register(_ answer: @escaping Answer) -> String {
        let name = UUID().uuidString
        
        lock.withLock { answers[name] = answer }
        
        return name
    }
    
    func remove(_ name: String) {
        lock.withLock { answers[name] = nil }
    }
    
    func call(_ name: String, payload: JSONValue) async throws -> BackendHookReply {
        guard let answer = lock.withLock({ answers[name] }) else {
            throw BackendHookUnknown("no process waits for hook '\(name)': the turn it ran in is over")
        }
        
        return await answer(payload)
    }
    
    // MARK: - Private
    private func shellWord(_ value: String) -> String {
        let safe = CharacterSet(
            charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_./-=,:@+"
        )
        
        if value.unicodeScalars.allSatisfy({ scalar in safe.contains(scalar) }) { return value }
        
        return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
