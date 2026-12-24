//
//  BackendHookReply.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation

/// What a backend's hook process writes and exits with.
struct BackendHookReply: Sendable, Equatable {
    // MARK: - Property
    let output: String
    let exitCode: Int32
    
    // MARK: - Initializer
    init(output: String = "", exitCode: Int32 = 0) {
        self.output = output
        self.exitCode = exitCode
    }
    
    /// The JSON a backend reads of its hook. A reply that cannot be written
    /// would leave the backend to go on, so it blocks.
    init(json: JSONValue) {
        guard let text = try? json.text() else {
            self.init(output: "forge: the hook's answer could not be written", exitCode: 2)
            
            return
        }
        
        self.init(output: text)
    }
    
    // MARK: - Public
    // MARK: - Private
}
