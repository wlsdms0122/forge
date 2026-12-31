//
//  RunFrame.swift
//  Forge
//
//  Created by JSilver on 12/30/26.
//

import Foundation

/// The run a task works for: what it starts is that run's, by that run's
/// grants. A closure of one run that another calls is performed in its own.
struct RunFrame: Sendable {
    // MARK: - Property
    static var current: RunFrame {
        RunFrame(context: WorkflowExecutionState.context, accessToken: WorkflowExecutionState.accessToken)
    }
    
    private let context: WorkflowExecutionContext?
    private let accessToken: String?
    
    // MARK: - Initializer
    private init(context: WorkflowExecutionContext?, accessToken: String?) {
        self.context = context
        self.accessToken = accessToken
    }
    
    // MARK: - Public
    func perform<Value: Sendable>(_ operation: @Sendable () async throws -> Value) async rethrows -> Value {
        // What the caller's entries say beside its run, as the session they
        // belong to, holds for these too.
        let metadata = (LogContext.metadata?.dict ?? [:])
            .merging(context?.asPayload ?? [:]) { _, own in own }
        
        return try await WorkflowExecutionState.$context.withValue(context) {
            try await WorkflowExecutionState.$accessToken.withValue(accessToken) {
                try await LogContext.$metadata.withValue(LogPayload(metadata)) {
                    try await operation()
                }
            }
        }
    }
    
    // MARK: - Private
}
