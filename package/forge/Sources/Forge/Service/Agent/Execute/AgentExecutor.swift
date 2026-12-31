//
//  AgentExecutor.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

struct AgentExecutor: Sendable {
    // MARK: - Property
    let preInterceptors: [any PreInterceptor]
    let postInterceptors: [any PostInterceptor]
    let errorInterceptors: [any ErrorInterceptor]
    
    // MARK: - Initializer
    init(
        preInterceptors: [any PreInterceptor] = [],
        postInterceptors: [any PostInterceptor] = [],
        errorInterceptors: [any ErrorInterceptor] = []
    ) {
        self.preInterceptors = preInterceptors
        self.postInterceptors = postInterceptors
        self.errorInterceptors = errorInterceptors
    }
    
    // MARK: - Public
    func run(_ invocation: AgentInvocation, on backend: any Backend) async throws -> AgentInvocationResult {
        let started = ContinuousClock.now
        let response = try await respond(to: invocation, on: backend)
        
        return AgentInvocationResult(response, durationMs: (ContinuousClock.now - started).milliseconds)
    }
    
    /// Compacts the session's conversation with the backend's own compaction.
    /// The turns the compaction takes are invocations like any other.
    func compact(
        _ session: any BackendSession,
        agent: Agent,
        on backend: any CompactingBackend,
        toolCalls: (any ToolCallObserving)? = nil,
        onQuota: AgentInvocation.QuotaHandler? = nil
    ) async throws -> AgentInvocationResult {
        let started = ContinuousClock.now
        let response = try await backend.compact(session) { prompt in
            try await respond(
                to: AgentInvocation(
                    id: UUID().uuidString,
                    agent: agent,
                    prompt: prompt,
                    session: session,
                    toolCalls: toolCalls,
                    onQuota: onQuota
                ),
                on: backend
            )
        }
        
        return AgentInvocationResult(response, durationMs: (ContinuousClock.now - started).milliseconds)
    }
    
    // MARK: - Private
    private func respond(to original: AgentInvocation, on backend: any Backend) async throws -> BackendResponse {
        var invocation = original
        
        do {
            for interceptor in preInterceptors {
                invocation = try await interceptor.before(invocation)
            }
            
            let response = try await backend.invoke(invocation)
            
            for interceptor in postInterceptors {
                await interceptor.after(invocation, response)
            }
            
            return response
        } catch {
            for interceptor in errorInterceptors {
                let action = await interceptor.onError(invocation, error)
                
                switch action {
                case .propagate:
                    continue
                
                case let .substitute(response):
                    for postInterceptor in postInterceptors {
                        await postInterceptor.after(invocation, response)
                    }
                    
                    return response
                }
            }
            
            throw error
        }
    }
}
