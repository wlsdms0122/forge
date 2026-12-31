//
//  SessionRecord.swift
//  Forge
//
//  Created by JSilver on 11/22/26.
//

import Foundation

/// What the daemon keeps of a named session between invokes. The conversation
/// itself is the backend's; `handle` is how the backend finds it again.
struct SessionRecord: Sendable, Equatable, Codable {
    enum CodingKeys: String, CodingKey {
        case provider
        case handle
        case model
        case effort
        case permission
        case createdAt = "created_at"
        case usedAt = "used_at"
        case turns
        case contextTokens = "context_tokens"
        case compact
        case compactMode = "compact_mode"
        case compactions
        case needsSessionStart = "needs_session_start"
        case needsContextStart = "needs_context_start"
        case summary
        case hasTurns = "has_turns"
    }
    
    // MARK: - Property
    let provider: String
    var handle: JSONValue
    let model: String?
    let effort: String?
    let permission: String?
    let createdAt: String
    var usedAt: String
    var turns: Int
    /// The conversation's size as its last turn ended; nil until a turn reports one.
    var contextTokens: Int?
    /// When the daemon compacts the session an invoke takes up.
    let compact: CompactionPolicy
    /// Whose compaction shrinks the conversation.
    let compactMode: CompactionMode
    /// How many times the daemon has compacted the conversation.
    var compactions: Int
    /// Whether the session started and no invoke's `session_start` handler has run since.
    var needsSessionStart: Bool
    /// Whether the conversation holds no context a `context_start` handler built.
    var needsContextStart: Bool
    /// What Forge's compaction left of the conversation it replaced, until a
    /// turn of the one in its place has opened with it.
    var summary: String?
    /// Whether a turn has gone into the conversation since it was opened or last compacted.
    var hasTurns: Bool
    
    /// The events no invoke's hook has run for yet.
    var due: Set<AgentSessionEvent> {
        get {
            var due: Set<AgentSessionEvent> = []
            
            if needsSessionStart { due.insert(.sessionStart) }
            if needsContextStart { due.insert(.contextStart) }
            
            return due
        }
        set {
            needsSessionStart = newValue.contains(.sessionStart)
            needsContextStart = newValue.contains(.contextStart)
        }
    }
    
    // MARK: - Initializer
    init(
        provider: String,
        handle: JSONValue,
        model: String?,
        effort: String? = nil,
        permission: String?,
        createdAt: String,
        usedAt: String,
        turns: Int,
        contextTokens: Int? = nil,
        compact: CompactionPolicy,
        compactMode: CompactionMode,
        compactions: Int = 0,
        needsSessionStart: Bool = true,
        needsContextStart: Bool = true,
        summary: String? = nil,
        hasTurns: Bool = false
    ) {
        self.provider = provider
        self.handle = handle
        self.model = model
        self.effort = effort
        self.permission = permission
        self.createdAt = createdAt
        self.usedAt = usedAt
        self.turns = turns
        self.contextTokens = contextTokens
        self.compact = compact
        self.compactMode = compactMode
        self.compactions = compactions
        self.needsSessionStart = needsSessionStart
        self.needsContextStart = needsContextStart
        self.summary = summary
        self.hasTurns = hasTurns
    }
    
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        provider = try container.decode(String.self, forKey: .provider)
        handle = try container.decode(JSONValue.self, forKey: .handle)
        model = try container.decodeIfPresent(String.self, forKey: .model)
        effort = try container.decodeIfPresent(String.self, forKey: .effort)
        // Null is a session made without one. A record that does not hold the
        // key does not say what its session is let do.
        permission = try container.decode(String?.self, forKey: .permission)
        createdAt = try container.decode(String.self, forKey: .createdAt)
        usedAt = try container.decode(String.self, forKey: .usedAt)
        turns = try container.decode(Int.self, forKey: .turns)
        contextTokens = try container.decodeIfPresent(Int.self, forKey: .contextTokens)
        compact = try container.decode(CompactionPolicy.self, forKey: .compact)
        // A record that names no mode is of a session that chose none.
        compactMode = try container.decodeIfPresent(CompactionMode.self, forKey: .compactMode) ?? .automatic
        compactions = try container.decode(Int.self, forKey: .compactions)
        needsSessionStart = try container.decode(Bool.self, forKey: .needsSessionStart)
        needsContextStart = try container.decode(Bool.self, forKey: .needsContextStart)
        summary = try container.decodeIfPresent(String.self, forKey: .summary)
        // A turn that ends well takes the summary with it, so one still on
        // record waits for the first turn of its conversation.
        hasTurns = try container.decodeIfPresent(Bool.self, forKey: .hasTurns) ?? (summary == nil)
    }
    
    // MARK: - Public
    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        try container.encode(provider, forKey: .provider)
        try container.encode(handle, forKey: .handle)
        try container.encodeIfPresent(model, forKey: .model)
        try container.encodeIfPresent(effort, forKey: .effort)
        try container.encode(permission, forKey: .permission)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(usedAt, forKey: .usedAt)
        try container.encode(turns, forKey: .turns)
        try container.encodeIfPresent(contextTokens, forKey: .contextTokens)
        try container.encode(compact, forKey: .compact)
        try container.encode(compactMode, forKey: .compactMode)
        try container.encode(compactions, forKey: .compactions)
        try container.encode(needsSessionStart, forKey: .needsSessionStart)
        try container.encode(needsContextStart, forKey: .needsContextStart)
        try container.encodeIfPresent(summary, forKey: .summary)
        try container.encode(hasTurns, forKey: .hasTurns)
    }
    
    /// The record of the same session starting a new conversation.
    func restarted(handle: JSONValue, at time: String) -> SessionRecord {
        SessionRecord(
            provider: provider,
            handle: handle,
            model: model,
            effort: effort,
            permission: permission,
            createdAt: time,
            usedAt: time,
            turns: 0,
            compact: compact,
            compactMode: compactMode
        )
    }
    
    // MARK: - Private
}
