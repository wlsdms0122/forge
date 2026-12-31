//
//  AgentService.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

/// The live agent seam over forge's invoke executor. The session is ambient:
/// `withSession` binds it to the task and `send` speaks through whatever session
/// the current task carries, so the session follows structured concurrency's
/// task-local scoping.
struct AgentService: AgentServing {
    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var claimed = false
        
        func claim() -> Bool {
            lock.withLock {
                guard !claimed else { return false }
                
                claimed = true
                
                return true
            }
        }
    }
    
    // MARK: - Property
    private static let category = "session"
    
    let executor: AgentExecutor
    let sessions: SessionStore
    let providerStatus: ProviderStatusStore?
    /// What an invoke that opens its session now opens it with.
    let configuration: @Sendable () async -> InvokeConfiguration
    
    // MARK: - Initializer
    init(
        executor: AgentExecutor,
        sessions: SessionStore,
        providerStatus: ProviderStatusStore? = nil,
        configuration: @escaping @Sendable () async -> InvokeConfiguration
    ) {
        self.executor = executor
        self.sessions = sessions
        self.providerStatus = providerStatus
        self.configuration = configuration
    }
    
    // MARK: - Public
    func withSession<Value: Sendable>(
        _ settings: AgentSessionSettings,
        lifecycle: AgentSessionLifecycle,
        body: @Sendable () async throws -> Value
    ) async throws -> Value {
        // A shared session is a conditional join: with an outer session the
        // settings are ignored and the body joins it, without one they open a
        // new session. Callers cannot know at authoring time which side they
        // will land on.
        if settings.session == .shared, let current = AgentSession.current {
            return try await bind(current.session, lifecycle: lifecycle.joining(current.lifecycle, onDroppedFailure: Self.logHandlerFailure), body: body)
        }
        
        // A session without a name ends with this invoke, and no other invoke can ask for it.
        guard case let .named(name) = settings.session else {
            let session = try open(settings, with: await configuration())
            
            return try await bind(session, lifecycle: lifecycle, body: body)
        }
        
        // An invoke around this one already holds the name, so waiting for it
        // would wait for this task itself.
        if let held = AgentSession.held[name] {
            return try await bind(held.session, lifecycle: lifecycle.joining(held.lifecycle, onDroppedFailure: Self.logHandlerFailure), body: body)
        }
        
        guard !AgentSession.heldByWaitingInvokes.contains(name) else {
            throw SessionStoreError.heldAround(name.rawValue)
        }
        
        try await sessions.acquire(name, as: .invoke(runID: WorkflowExecutionState.context?.runID))
        
        do {
            // Read once the wait is over, so a reload during it is in force here.
            let session = try await enter(name: name, settings: settings, with: await configuration())
            let value = try await bind(session, lifecycle: lifecycle, body: body)
            
            await sessions.release(name)
            
            return value
        } catch {
            await sessions.release(name)
            
            throw error
        }
    }
    
    func send(
        prompt: String,
        attachments: [Attachment],
        slots: any StepSlotProviding,
        onEvent: @escaping @Sendable (AgentTurnEvent) async -> Void
    ) async throws -> String {
        guard let binding = AgentSession.current else {
            throw AgentSessionMissing(
                "agent step has no active agent session: run it inside an `invoke`'s"
                    + " steps (directly, or via dispatch from within one)"
            )
        }
        
        try binding.session.backend.validate(attachments)
        
        return try await exchange(
            prompt,
            attachments: attachments,
            through: binding,
            slots: slots,
            onEvent: onEvent
        )
        .text
    }
    
    func compact(slots: any StepSlotProviding) async throws -> Bool {
        guard let binding = AgentSession.current else {
            throw AgentSessionMissing(
                "compact step has no active agent session: run it inside an `invoke`'s"
                    + " steps (directly, or via dispatch from within one)"
            )
        }
        
        let session = binding.session
        
        guard session.hasTurns else { return false }
        
        do {
            try await compact(session, for: .requested, with: binding.lifecycle, slots: slots)
        } catch let lost as BackendSessionLost {
            // As a turn does: only a kept session's first step can find
            // the conversation gone, and the new one holds nothing yet.
            guard case let .record(record, name, isConfirmed: false) = session.keeping else {
                throw lost.exit
            }
            
            try await renew(session, named: name, from: record)
            
            return false
        }
        
        return true
    }
    
    // MARK: - Private
    /// The model, the effort and the permission are the session's; the working
    /// directory and the environment are each invoke's own.
    private static func agent(
        model: String?,
        effort: String?,
        permission: String?,
        settings: AgentSessionSettings
    ) throws -> Agent {
        for (name, value) in [("effort", effort), ("permission", permission), ("cwd", settings.cwd)] where value == "" {
            throw AgentValidationError("invoke: \(name) is empty; left out or null, it is unset")
        }
        
        let environment = SubprocessEnv.merge(
            baseline: SubprocessEnv.baseline(accessToken: WorkflowExecutionState.accessToken),
            specOverride: settings.environment
        ) ?? [:]
        
        return try Agent(
            model: model,
            effort: effort,
            permission: permission,
            workingDirectory: settings.cwd,
            environment: environment
        )
    }
    
    /// The body speaks through the session with this lifecycle.
    private func bind<Value: Sendable>(
        _ session: AgentSession,
        lifecycle: AgentSessionLifecycle,
        body: @Sendable () async throws -> Value
    ) async throws -> Value {
        let binding = AgentSessionBinding(session: session, lifecycle: lifecycle)
        var held = AgentSession.held
        
        if let name = session.name { held[name] = binding }
        
        return try await AgentSession.$current.withValue(binding) {
            try await AgentSession.$held.withValue(held) {
                try await body()
            }
        }
    }
    
    /// A session that ends with its invoke, on the backend the settings name.
    private func open(
        _ settings: AgentSessionSettings,
        with configuration: InvokeConfiguration
    ) throws -> AgentSession {
        let agent = try Self.agent(
            model: settings.model ?? configuration.defaultModel?.spelling,
            effort: settings.effort,
            permission: settings.permission,
            settings: settings
        )
        let provider = try configuration.backends.name(provider: agent.provider)
        let backend = try configuration.backends.resolve(provider: provider)
        
        guard settings.compactMode != .provider || backend is any CompactingBackend else {
            throw AgentValidationError(
                "invoke: compact_mode is provider, and \(provider)"
                    + " has no compaction of its own"
            )
        }
        
        if case let .limit(tokens) = settings.compact, tokens < 1 {
            throw AgentValidationError("invoke: compact's limit must be above 0 tokens, and is \(tokens)")
        }
        
        try backend.validate(agent)
        
        return AgentSession(
            agent: agent,
            provider: provider,
            backend: backend,
            backendConfiguration: configuration.configurations[provider],
            recordsQuota: settings.environment.isEmpty,
            compaction: settings.compact,
            compactionMode: settings.compactMode,
            compactionSettings: configuration.compaction,
            handle: backend.openSession(),
            keeping: .none
        )
    }
    
    /// The session a name stands for: the kept one where there is a record of
    /// this version, a new one from this invoke's settings where there is none.
    private func enter(
        name: SessionName,
        settings: AgentSessionSettings,
        with configuration: InvokeConfiguration
    ) async throws -> AgentSession {
        guard let record = try await keptRecord(of: name) else {
            let session = try open(settings, with: configuration)
            let now = ISO8601.string(Date())
            
            session.keeping = .record(
                SessionRecord(
                    provider: try configuration.backends.name(provider: session.agent.provider),
                    handle: try session.backend.record(of: session.handle),
                    model: settings.model ?? configuration.defaultModel?.spelling,
                    effort: settings.effort,
                    permission: settings.permission,
                    createdAt: now,
                    usedAt: now,
                    turns: 0,
                    compact: settings.compact,
                    compactMode: settings.compactMode
                ),
                name: name,
                isConfirmed: true
            )
            
            return session
        }
        
        // A session made without a model still runs on the backend its record
        // names, whatever is registered by now.
        let backend = try configuration.backends.resolve(provider: record.provider)
        let agent = try Self.agent(
            model: record.model ?? record.provider,
            effort: record.effort,
            permission: record.permission,
            settings: settings
        )
        
        try backend.validate(agent)
        
        // A summary on record waits for a turn to finish in the conversation it
        // opens. The one the handle names may have taken a turn that failed,
        // and a backend opens a conversation under an id once.
        let opensAnew = record.summary != nil
        
        return AgentSession(
            agent: agent,
            provider: record.provider,
            backend: backend,
            backendConfiguration: configuration.configurations[record.provider],
            recordsQuota: settings.environment.isEmpty,
            compaction: record.compact,
            compactionMode: record.compactMode,
            compactionSettings: configuration.compaction,
            handle: opensAnew ? backend.openSession() : try backend.session(from: record.handle),
            keeping: .record(record, name: name, isConfirmed: opensAnew),
            contextTokens: record.contextTokens,
            usedAt: ISO8601.parse(record.usedAt),
            due: record.due,
            summary: record.summary,
            hasTurns: record.hasTurns
        )
    }
    
    /// The record kept under the name. One this version does not know does not
    /// say what its session is let do, so no session is taken up from it.
    private func keptRecord(of name: SessionName) async throws -> SessionRecord? {
        do {
            return try await sessions.record(name)
        } catch let SessionStoreError.unrecognized(_, reason) {
            await Log.shared.append(
                "session.unrecognized",
                LogPayload(["session": name.rawValue, "reason": reason]),
                level: .warn,
                category: Self.category
            )
            
            return nil
        }
    }
    
    private func turn(
        _ prompt: String,
        attachments: [Attachment],
        in session: AgentSession,
        toolCalls: (any ToolCallObserving)?,
        onEvent: @escaping AgentInvocation.EventHandler
    ) async throws -> AgentInvocationResult {
        let invocation = AgentInvocation(
            id: UUID().uuidString,
            agent: session.agent,
            prompt: session.summary
                .map { summary in session.compactionSettings.summary.opening(prompt, after: summary) } ?? prompt,
            attachments: attachments,
            session: session.handle,
            toolCalls: toolCalls,
            onEvent: onEvent,
            onQuota: quotaHandler(for: session)
        )
        let result = try await logged(in: session) { try await executor.run(invocation, on: session.backend) }
        
        // The conversation that took the prompt took the summary with it.
        session.summary = nil
        
        return result
    }
    
    /// The log entries of what runs inside say which kept session they belong to.
    private func logged<Value: Sendable>(
        in session: AgentSession,
        _ operation: @Sendable () async throws -> Value
    ) async throws -> Value {
        guard let name = session.name else { return try await operation() }
        
        var metadata = LogContext.metadata?.dict ?? [:]
        metadata["session"] = name.rawValue
        
        return try await LogContext.$metadata.withValue(LogPayload(metadata)) {
            try await operation()
        }
    }
    
    /// The backend lost the conversation, so the name starts a new one.
    private func renew(
        _ session: AgentSession,
        named name: SessionName,
        from record: SessionRecord
    ) async throws {
        session.handle = session.backend.openSession()
        session.usedAt = nil
        // A handler this happens during runs its turns in the new
        // conversation, so its event is not due once more.
        try startOver(session, due: Set(AgentSessionEvent.allCases).subtracting(session.running))
        
        await Log.shared.append(
            "session.lost",
            LogPayload(["session": name.rawValue, "provider": record.provider]),
            category: Self.category
        )
    }
    
    /// The agent left the conversation for an empty one, where the session goes on.
    private func cleared(_ session: AgentSession) async throws {
        try startOver(session, due: Set(AgentSessionEvent.allCases))
        
        if let name = session.name { await sessions.deleteJournal(name) }
        
        try await keep(session, isConfirmed: true) { _ in }
        
        await Log.shared.append(
            "session.cleared",
            LogPayload(session.name.map { name in ["session": name.rawValue] } ?? [:]),
            category: Self.category
        )
    }
    
    /// The session's handle names a conversation that holds nothing yet.
    private func startOver(_ session: AgentSession, due: Set<AgentSessionEvent>) throws {
        session.contextTokens = nil
        session.hasTurns = false
        session.due = due
        
        guard case let .record(record, name, _) = session.keeping else { return }
        
        session.keeping = .record(
            record.restarted(
                handle: try session.backend.record(of: session.handle),
                at: ISO8601.string(Date())
            ),
            name: name,
            isConfirmed: true
        )
    }
    
    /// One turn of the session between the handlers of its two events. The
    /// turns a handler sends pass through here and call for neither.
    private func exchange(
        _ prompt: String,
        attachments: [Attachment],
        through binding: AgentSessionBinding,
        slots: any StepSlotProviding,
        onEvent: @escaping @Sendable (AgentTurnEvent) async -> Void
    ) async throws -> AgentInvocationResult {
        let session = binding.session
        let isHandlerTurn = !session.running.isEmpty || session.isRunningTurnHandler
        let lifecycle = isHandlerTurn ? AgentSessionLifecycle() : binding.lifecycle
        
        do {
            try await prepare(session, with: binding.lifecycle, slots: slots)
        } catch let lost as BackendSessionLost {
            try await restart(session, after: lost)
            try await prepare(session, with: binding.lifecycle, slots: slots)
        }
        
        let observed = ObservedToolCalls()
        let result: AgentInvocationResult
        
        // A turn its start handler was called for ends at its end handler,
        // whether the start handler, the turn or neither failed.
        do {
            if let onTurnStart = lifecycle.onTurnStart {
                try await handlingTurn(of: session) { try await onTurnStart(prompt) }
                // The handler may have compacted the conversation.
                try await startIfDue(session, with: binding.lifecycle)
            }
            
            result = try await deliver(
                prompt,
                attachments: attachments,
                through: binding,
                slots: slots,
                observed: observed,
                onEvent: onEvent
            )
        } catch {
            if let onTurnEnd = lifecycle.onTurnEnd {
                let turn = AgentTurn(
                    prompt: prompt,
                    isFailed: true,
                    text: Self.message(of: error),
                    tools: observed.settled(),
                    unread: session.takeUnread()
                )
                
                // The step fails as the turn did, whatever its handler does.
                do {
                    try await handlingTurn(of: session) { try await onTurnEnd(turn) }
                } catch let handlerError {
                    await Self.logHandlerFailure(of: "turn_end", handlerError)
                }
            }
            
            throw error
        }
        
        if let onTurnEnd = lifecycle.onTurnEnd {
            let turn = AgentTurn(
                prompt: prompt,
                isFailed: false,
                text: result.text,
                tools: result.toolEvents.map { event in ToolCall(event) },
                unread: session.takeUnread()
            )
            
            try await handlingTurn(of: session) { try await onTurnEnd(turn) }
        }
        
        return result
    }
    
    /// The loop an agent process of the session runs in. What goes unread in
    /// it waits in the session for the next `turn_end`.
    private static func loop(
        over session: AgentSession,
        with lifecycle: AgentSessionLifecycle,
        slots: any StepSlotProviding
    ) -> ToolEventLoop {
        ToolEventLoop(lifecycle: lifecycle, slots: slots) { unread in session.unread += unread }
    }
    
    private func handlingTurn(
        of session: AgentSession,
        _ handler: @Sendable () async throws -> Void
    ) async throws {
        session.isRunningTurnHandler = true
        
        defer { session.isRunningTurnHandler = false }
        
        try await handler()
    }
    
    private static func logHandlerFailure(of event: String, _ error: any Error) async {
        await Log.shared.append(
            "session.handler_failed",
            LogPayload(["event": event, "message": message(of: error)]),
            level: .error,
            category: category
        )
    }
    
    private static func message(of error: any Error) -> String {
        (error as? any ForgeError)?.message ?? String(describing: error)
    }
    
    /// The turn itself, in the conversation the session has or, where a kept
    /// one's was gone, in a new one.
    private func deliver(
        _ prompt: String,
        attachments: [Attachment],
        through binding: AgentSessionBinding,
        slots: any StepSlotProviding,
        observed: ObservedToolCalls,
        onEvent: @escaping @Sendable (AgentTurnEvent) async -> Void
    ) async throws -> AgentInvocationResult {
        let session = binding.session
        let forward: @Sendable (AgentTurnEvent) async -> Void = { event in
            observed.record(event)
            await onEvent(event)
        }
        
        do {
            return try await turn(
                prompt,
                attachments: attachments,
                in: session,
                with: binding.lifecycle,
                slots: slots,
                onEvent: forward
            )
        } catch let lost as BackendSessionLost {
            observed.reset()
            try await restart(session, after: lost)
            try await prepare(session, with: binding.lifecycle, slots: slots)
            
            return try await turn(
                prompt,
                attachments: attachments,
                in: session,
                with: binding.lifecycle,
                slots: slots,
                onEvent: forward
            )
        }
    }
    
    /// Only a kept session's first turn can find the conversation gone and
    /// start over; later, the body has turns in it that a new conversation
    /// would not hold.
    private func restart(_ session: AgentSession, after lost: BackendSessionLost) async throws {
        guard case let .record(record, name, isConfirmed: false) = session.keeping else {
            throw lost.exit
        }
        
        try await renew(session, named: name, from: record)
    }
    
    /// What the conversation needs before a turn. The compaction is an agent
    /// process and holds a step slot; the handlers after it hold none, since
    /// their own turns take theirs.
    private func prepare(
        _ session: AgentSession,
        with lifecycle: AgentSessionLifecycle,
        slots: any StepSlotProviding
    ) async throws {
        try await compactIfDue(session, with: lifecycle, slots: slots)
        try await startIfDue(session, with: lifecycle)
    }
    
    /// One agent process holding a step slot, between the lifecycle's tool
    /// handlers, and the session's record of it.
    private func turn(
        _ prompt: String,
        attachments: [Attachment],
        in session: AgentSession,
        with lifecycle: AgentSessionLifecycle,
        slots: any StepSlotProviding,
        onEvent: @escaping @Sendable (AgentTurnEvent) async -> Void
    ) async throws -> AgentInvocationResult {
        let journalName = session.running.contains(.contextStart) ? nil : session.name
        let startEntry: SessionJournalEntry? = journalName == nil ? nil : .turnStart(
            prompt: SessionJournal.capped(prompt, limit: SessionJournal.promptCharacterLimit),
            attachments: attachments.map { attachment in
                SessionJournalEntry.AttachmentReference(path: attachment.path, kind: attachment.kind.rawValue)
            }
        )
        let started = Flag()
        let recordStart: @Sendable () async -> Void = {
            guard let journalName, let startEntry, started.claim() else { return }
            
            await self.sessions.appendJournal(startEntry, for: journalName)
        }
        let loop = Self.loop(over: session, with: lifecycle, slots: slots)
        let result: AgentInvocationResult
        
        do {
            result = try await loop.run(telling: { event in
                if let journalName {
                    await recordStart()
                    await self.sessions.appendJournal(SessionJournal.entry(for: event), for: journalName)
                }
                
                await onEvent(event)
            }) { toolCalls, onEvent in
                try await turn(prompt, attachments: attachments, in: session, toolCalls: toolCalls, onEvent: onEvent)
            }
        } catch let lost as BackendSessionLost {
            throw lost
        } catch {
            if let journalName {
                await recordStart()
                await sessions.appendJournal(
                    .turnFailed(error: SessionJournal.capped(Self.message(of: error), limit: SessionJournal.errorCharacterLimit)),
                    for: journalName
                )
            }
            
            throw error
        }
        
        session.usedAt = Date()
        
        guard !result.isCleared else {
            try await cleared(session)
            
            return result
        }
        
        if let journalName {
            await recordStart()
            await sessions.appendJournal(
                .turnEnd(text: SessionJournal.capped(result.text, limit: SessionJournal.messageCharacterLimit)),
                for: journalName
            )
            
            if result.isCompacted { await sessions.appendJournal(.compacted, for: journalName) }
        }
        
        guard result.isCompacted else {
            session.contextTokens = result.contextTokens ?? session.contextTokens
            session.hasTurns = true
            
            try await keep(session, isConfirmed: true) { record in record.turns += 1 }
            
            return result
        }
        
        await compacted(session, by: result, reason: .turn)
        
        try await keep(session, isConfirmed: true) { record in
            record.turns += 1
            record.compactions += 1
        }
        
        return result
    }
    
    /// Runs the handler of each event that is due, and an invoke that brings
    /// none for an event leaves it due. A handler's own turns pass through here
    /// while it runs, and wait for the events before its own alone: one is due
    /// where such a turn found the conversation gone.
    private func startIfDue(_ session: AgentSession, with lifecycle: AgentSessionLifecycle) async throws {
        for event in AgentSessionEvent.allCases {
            guard !session.running.contains(event) else { return }
            guard session.due.contains(event), let handler = lifecycle.handler(for: event) else { continue }
            
            // Taken off before the handler runs, so the event happening again
            // during it leaves it due once more.
            session.due.remove(event)
            session.running.insert(event)
            
            do {
                try await handler()
            } catch {
                session.running.remove(event)
                session.due.insert(event)
                
                throw error
            }
            
            session.running.remove(event)
            
            // A handler that ran is on record before what comes after it can
            // fail; until a turn has finished there is no conversation to keep.
            guard case let .record(_, _, isConfirmed) = session.keeping, session.usedAt != nil else { continue }
            
            try await keep(session, isConfirmed: isConfirmed) { _ in }
        }
    }
    
    /// An invoke that takes up a kept conversation past its sizes compacts it
    /// before the first turn. Once the invoke has a turn in it, the body's
    /// turns stand on one another and the conversation is left whole.
    private func compactIfDue(
        _ session: AgentSession,
        with lifecycle: AgentSessionLifecycle,
        slots: any StepSlotProviding
    ) async throws {
        guard
            case .record(_, _, isConfirmed: false) = session.keeping,
            let reason = compactionReason(for: session)
        else {
            return
        }
        
        try await compact(session, for: reason, with: lifecycle, slots: slots)
    }
    
    private func compact(
        _ session: AgentSession,
        for reason: CompactionReason,
        with lifecycle: AgentSessionLifecycle,
        slots: any StepSlotProviding
    ) async throws {
        let result = try await Self.loop(over: session, with: lifecycle, slots: slots).run { toolCalls in
            try await logged(in: session) {
                guard let backend = session.compactingBackend else {
                    return try await summarize(session, toolCalls: toolCalls)
                }
                
                return try await executor.compact(
                    session.handle,
                    agent: session.agent,
                    on: backend,
                    toolCalls: toolCalls,
                    onQuota: quotaHandler(for: session)
                )
            }
        }
        
        guard result.isCompacted else {
            throw BackendProtocolViolation(
                "the compaction left the conversation as it was"
                    + (session.name.map { name in " (session \(name.rawValue))" } ?? "")
            )
        }
        
        await compacted(session, by: result, reason: reason)
        
        if let name = session.name {
            if let summary = session.summary {
                await sessions.replaceJournal(for: name, withSummary: summary)
            } else {
                await sessions.appendJournal(.compacted, for: name)
            }
        }
        
        try await keep(session, isConfirmed: true) { record in record.compactions += 1 }
    }
    
    /// Forge's own compaction. The size the summarizing turn measured is the
    /// old conversation's, so the new one has none until a turn reports it.
    private func summarize(
        _ session: AgentSession,
        toolCalls: (any ToolCallObserving)?
    ) async throws -> AgentInvocationResult {
        let compaction = session.compactionSettings.summary
        let result = try await executor.run(
            AgentInvocation(
                id: UUID().uuidString,
                agent: session.agent,
                prompt: compaction.request,
                session: session.handle,
                isSummaryRequest: true,
                toolCalls: toolCalls,
                onQuota: quotaHandler(for: session)
            ),
            on: session.backend
        )
        
        session.summary = try compaction.summary(in: result.text)
        session.handle = session.backend.openSession()
        
        return AgentInvocationResult(
            text: result.text,
            usage: result.usage,
            toolEvents: result.toolEvents,
            durationMs: result.durationMs,
            isCompacted: true
        )
    }
    
    /// A summary stands where the context a handler built was, and the
    /// conversation is as large as the turns after the cut measured it.
    private func compacted(
        _ session: AgentSession,
        by result: AgentInvocationResult,
        reason: CompactionReason
    ) async {
        var payload: [String: Any] = [
            "reason": reason.rawValue,
            "by": session.summary == nil ? "provider" : "builtin",
            "duration_ms": result.durationMs
        ]
        
        if let size = session.contextTokens { payload["context_tokens"] = size }
        if let name = session.name { payload["session"] = name.rawValue }
        
        session.contextTokens = result.contextTokens
        session.hasTurns = false
        session.due.insert(.contextStart)
        
        await Log.shared.append("session.compacted", LogPayload(payload), category: Self.category)
    }
    
    private func compactionReason(for session: AgentSession) -> CompactionReason? {
        guard let size = session.contextTokens else { return nil }
        
        let limit: Int?
        
        switch session.compaction {
        case .automatic:
            limit = session.compactionSettings.contextLimit
        
        case .none:
            return nil
        
        case let .limit(own):
            limit = own
        }
        
        if let limit, size > limit { return .limit }
        
        guard
            let floor = session.compactionSettings.coldCompactFloor,
            size > floor,
            let lifetime = session.backend.cacheLifetime,
            let usedAt = session.usedAt,
            Date().timeIntervalSince(usedAt) > Double(lifetime.components.seconds)
        else {
            return nil
        }
        
        return .cold
    }
    
    private func quotaHandler(for session: AgentSession) -> AgentInvocation.QuotaHandler? {
        guard let providerStatus, session.recordsQuota else { return nil }
        
        let provider = session.provider
        let configuration = session.backendConfiguration
        
        return { snapshot in
            await providerStatus.recordQuota(snapshot, for: provider, configuration: configuration)
        }
    }
    
    /// The record follows the session, so a daemon that stops mid-invoke leaves
    /// the session where its last finished turn left it. `isConfirmed` is
    /// whether what is kept went through the session's handle.
    private func keep(
        _ session: AgentSession,
        isConfirmed: Bool,
        change: (inout SessionRecord) -> Void
    ) async throws {
        guard case .record(var record, let name, _) = session.keeping else { return }
        
        record.handle = try session.backend.record(of: session.handle)
        record.usedAt = session.usedAt.map(ISO8601.string) ?? record.usedAt
        record.contextTokens = session.contextTokens
        // A handler still running has not finished what its event calls for.
        record.due = session.due.union(session.running)
        record.summary = session.summary
        record.hasTurns = session.hasTurns
        change(&record)
        session.keeping = .record(record, name: name, isConfirmed: isConfirmed)
        
        try await sessions.write(record, for: name)
    }
}
