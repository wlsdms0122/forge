//
//  AgentExecutor.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

struct AgentExecutor: Sendable {
    // MARK: - Property
    let backends: BackendRegistry
    let preInterceptors: [any PreInterceptor]
    let postInterceptors: [any PostInterceptor]
    let errorInterceptors: [any ErrorInterceptor]
    
    // MARK: - Initializer
    init(
        backends: BackendRegistry,
        preInterceptors: [any PreInterceptor] = [],
        postInterceptors: [any PostInterceptor] = [],
        errorInterceptors: [any ErrorInterceptor] = []
    ) {
        self.backends = backends
        self.preInterceptors = preInterceptors
        self.postInterceptors = postInterceptors
        self.errorInterceptors = errorInterceptors
    }
    
    // MARK: - Public
    func run(_ invocation: AgentInvocation) async throws -> AgentInvocationResult {
        let started = ContinuousClock.now
        let response = try await respond(to: invocation)
        
        return AgentInvocationResult(response, durationMs: (ContinuousClock.now - started).milliseconds)
    }
    
    // Compacts the session's conversation with the backend's own compaction.
    // The turns the compaction takes are invocations like any other.
    func compact(
        _ session: any BackendSession,
        agent: Agent,
        on backend: any CompactingBackend,
        toolCalls: (any ToolCallObserving)? = nil
    ) async throws -> AgentInvocationResult {
        let started = ContinuousClock.now
        let response = try await backend.compact(session) { prompt in
            try await respond(
                to: AgentInvocation(
                    id: UUID().uuidString,
                    agent: agent,
                    prompt: prompt,
                    session: session,
                    toolCalls: toolCalls
                )
            )
        }
        
        return AgentInvocationResult(response, durationMs: (ContinuousClock.now - started).milliseconds)
    }
    
    // MARK: - Private
    private func respond(to original: AgentInvocation) async throws -> BackendResponse {
        var invocation = original
        
        do {
            for interceptor in preInterceptors {
                invocation = try await interceptor.before(invocation)
            }
            
            let backend = try backends.resolve(provider: invocation.agent.provider)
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
                
                case .substitute(let response):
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
