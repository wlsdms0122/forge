//
//  AgentInvocationResult.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct AgentInvocationResult: Sendable, Equatable {
    // MARK: - Property
    let text: String
    let usage: AgentUsage?
    let toolEvents: [ToolEvent]
    let durationMs: Int
    /// The conversation's size as the turn ended, where the backend reports it.
    let contextTokens: Int?
    /// Whether the backend compacted the conversation during the turn.
    let isCompacted: Bool
    /// Whether the agent left the conversation for an empty one during the turn.
    let isCleared: Bool
    
    // MARK: - Initializer
    init(
        text: String,
        usage: AgentUsage? = nil,
        toolEvents: [ToolEvent] = [],
        durationMs: Int,
        contextTokens: Int? = nil,
        isCompacted: Bool = false,
        isCleared: Bool = false
    ) {
        self.text = text
        self.usage = usage
        self.toolEvents = toolEvents
        self.durationMs = durationMs
        self.contextTokens = contextTokens
        self.isCompacted = isCompacted
        self.isCleared = isCleared
    }
    
    init(_ response: BackendResponse, durationMs: Int) {
        self.init(
            text: response.text,
            usage: response.usage,
            toolEvents: response.toolEvents,
            durationMs: durationMs,
            contextTokens: response.contextTokens,
            isCompacted: response.isCompacted,
            isCleared: response.isCleared
        )
    }
    
    // MARK: - Public
    /// The result with the calls of these names marked as denied, and what the
    /// agent was handed at the end of each, by the call's name.
    func denying(_ calls: Set<String>, adding contexts: [String: String]) -> AgentInvocationResult {
        guard !calls.isEmpty || !contexts.isEmpty else { return self }
        
        return AgentInvocationResult(
            text: text,
            usage: usage,
            toolEvents: toolEvents.map { event in
                guard let id = event.id else { return event }
                
                var event = event
                
                if calls.contains(id) { event.isDenied = true }
                
                event.addedContext = contexts[id]
                
                return event
            },
            durationMs: durationMs,
            contextTokens: contextTokens,
            isCompacted: isCompacted,
            isCleared: isCleared
        )
    }
    
    // MARK: - Private
}
