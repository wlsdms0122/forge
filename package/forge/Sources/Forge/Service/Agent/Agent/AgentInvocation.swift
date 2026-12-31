//
//  AgentInvocation.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct AgentInvocation: Sendable, Equatable {
    typealias EventHandler = @Sendable (AgentTurnEvent) -> Void
    typealias QuotaHandler = @Sendable (QuotaSnapshot) async -> Void
    
    // MARK: - Property
    let id: String
    let agent: Agent
    let prompt: String
    /// What logging records in place of `prompt` when a renewal summary is prepended.
    let loggedPrompt: String?
    let attachments: [Attachment]
    let session: (any BackendSession)?
    /// Whether the prompt asks the conversation for its summary, which is a
    /// reading of what is already there.
    let isSummaryRequest: Bool
    /// Who the backend tells of the turn's tool calls; nil where no one asks.
    let toolCalls: (any ToolCallObserving)?
    /// Told of what happens in the turn, in the order it happens; nil where no one listens.
    let onEvent: EventHandler?
    /// Told of quota snapshots observed during the turn; nil where unrecorded.
    let onQuota: QuotaHandler?
    
    // MARK: - Initializer
    init(
        id: String,
        agent: Agent,
        prompt: String,
        loggedPrompt: String? = nil,
        attachments: [Attachment] = [],
        session: (any BackendSession)? = nil,
        isSummaryRequest: Bool = false,
        toolCalls: (any ToolCallObserving)? = nil,
        onEvent: EventHandler? = nil,
        onQuota: QuotaHandler? = nil
    ) {
        self.id = id
        self.agent = agent
        self.prompt = prompt
        self.loggedPrompt = loggedPrompt
        self.attachments = attachments
        self.session = session
        self.isSummaryRequest = isSummaryRequest
        self.toolCalls = toolCalls
        self.onEvent = onEvent
        self.onQuota = onQuota
    }
    
    // MARK: - Public
    static func == (left: AgentInvocation, right: AgentInvocation) -> Bool {
        left.id == right.id
            && left.agent == right.agent
            && left.prompt == right.prompt
            && left.attachments == right.attachments
    }
    
    // MARK: - Private
}
