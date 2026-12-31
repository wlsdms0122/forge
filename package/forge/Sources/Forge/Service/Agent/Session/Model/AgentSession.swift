//
//  AgentSession.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

/// One invoke's hold on a session. Turns go through a session one at a time,
/// so nothing guards the state a turn moves.
final class AgentSession: @unchecked Sendable {
    // MARK: - Property
    // The session the agent turns of the current task speak through.
    @TaskLocal static var current: AgentSessionBinding?
    // The sessions the invokes around the current task hold, by name.
    @TaskLocal static var held: [SessionName: AgentSessionBinding] = [:]
    // The names held by invokes that wait for the current task: those around
    // a fan-out it is a piece of, or around a turn whose tool it handles. It
    // cannot join them, and waiting for one waits for itself.
    @TaskLocal static var heldByWaitingInvokes: Set<SessionName> = []
    
    var agent: Agent
    var provider: String
    var backend: any Backend
    var backendConfiguration: BackendConfiguration?
    /// Whether turns in this session record quota into the provider status store.
    let recordsQuota: Bool
    // When the daemon compacts the session an invoke takes up.
    var compaction: CompactionPolicy
    // Whose compaction shrinks the conversation.
    var compactionMode: CompactionMode
    let compactionSettings: CompactionSettings
    
    var handle: any BackendSession
    var keeping: SessionKeeping
    // The conversation's size as its last turn ended; nil until a turn reports one.
    var contextTokens: Int?
    // When the session's last turn ended; nil before its first.
    var usedAt: Date?
    // The events that happened and no invoke's handler has run for yet.
    var due: Set<AgentSessionEvent>
    // The events whose handlers are running; their own turns go out without
    // one. The session's runs inside the context's where a turn of the latter
    // found the conversation gone.
    var running: Set<AgentSessionEvent> = []
    // A handler of a turn's event is running; its own turns call for none.
    var isRunningTurnHandler = false
    // What Forge's compaction left of the conversation it replaced; the first
    // turn of the one in its place opens with it.
    var summary: String?
    // Whether a turn has gone into the conversation since it was opened or last compacted.
    var hasTurns: Bool
    /// Settings changed in place by the entering invoke, written to the record
    /// once a turn or compaction succeeds.
    var pendingSettings: SessionRenewalTarget?
    /// A renewal due before the invoke's first turn or compaction step.
    var pendingRenewal: SessionPendingRenewal?
    // What `tool_end` handlers returned and no agent is known to have read,
    // since the last `turn_end`.
    var unread: [AddedContext] = []
    
    // The name of a kept session; nil for one that ends with its invoke.
    var name: SessionName? {
        guard case let .record(_, name, _) = keeping else { return nil }
        
        return name
    }
    
    // The backend's own compaction, where the session takes it.
    var compactingBackend: (any CompactingBackend)? {
        compactionMode == .builtin ? nil : backend as? any CompactingBackend
    }
    
    /// Target settings representing this session as it currently stands (including
    /// any pending in-place update).
    var effectiveTarget: SessionRenewalTarget {
        if let pendingSettings { return pendingSettings }
        
        let storedModel: String?
        let storedEffort: String?
        let storedPermission: String?
        
        if case let .record(record, _, _) = keeping {
            storedModel = record.model
            storedEffort = record.effort
            storedPermission = record.permission
        } else {
            storedModel = agent.model?.spelling
            storedEffort = agent.effort
            storedPermission = agent.permission
        }
        
        return SessionRenewalTarget(
            agent: agent,
            provider: provider,
            backend: backend,
            backendConfiguration: backendConfiguration,
            model: storedModel,
            effort: storedEffort,
            permission: storedPermission,
            compaction: compaction,
            compactionMode: compactionMode
        )
    }
    
    // MARK: - Initializer
    init(
        agent: Agent,
        provider: String,
        backend: any Backend,
        backendConfiguration: BackendConfiguration? = nil,
        recordsQuota: Bool = true,
        compaction: CompactionPolicy,
        compactionMode: CompactionMode,
        compactionSettings: CompactionSettings,
        handle: any BackendSession,
        keeping: SessionKeeping,
        contextTokens: Int? = nil,
        usedAt: Date? = nil,
        due: Set<AgentSessionEvent> = Set(AgentSessionEvent.allCases),
        summary: String? = nil,
        hasTurns: Bool = false,
        pendingSettings: SessionRenewalTarget? = nil,
        pendingRenewal: SessionPendingRenewal? = nil
    ) {
        self.agent = agent
        self.provider = provider
        self.backend = backend
        self.backendConfiguration = backendConfiguration
        self.recordsQuota = recordsQuota
        self.compaction = compaction
        self.compactionMode = compactionMode
        self.compactionSettings = compactionSettings
        self.handle = handle
        self.keeping = keeping
        self.contextTokens = contextTokens
        self.usedAt = usedAt
        self.due = due
        self.summary = summary
        self.hasTurns = hasTurns
        self.pendingSettings = pendingSettings
        self.pendingRenewal = pendingRenewal
    }
    
    // MARK: - Public
    /// Runs work apart from the sessions around it, as a piece of a fan-out
    /// and a tool handler run: no `invoke` is around it, and it knows which
    /// names the task around it holds.
    static func apart<T: Sendable>(
        _ work: @Sendable () async throws -> T
    ) async throws -> T {
        let around = heldByWaitingInvokes.union(held.keys)
        
        return try await $current.withValue(nil) {
            try await $held.withValue([:]) {
                try await $heldByWaitingInvokes.withValue(around) {
                    try await work()
                }
            }
        }
    }
    
    /// The unread, for the `turn_end` that is handed them.
    func takeUnread() -> [AddedContext] {
        defer { unread = [] }
        
        return unread
    }
    
    // MARK: - Private
}
