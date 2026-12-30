//
//  WorkflowScheduler.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

actor WorkflowScheduler {
    private struct RunHandle {
        // MARK: - Property
        let task: Task<Void, Never>
        let token: UInt64
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    let workflows: WorkflowReader
    let store: ScheduleStore
    let ledger: FireLedger
    let runner: WorkflowRunner
    let tickIntervalSeconds: Int
    
    /// Of those that fire alone.
    private var nextFire: [ScheduleKey: Date] = [:]
    /// What the next fire of each was counted by: another one counts it anew.
    private var seenStandings: [ScheduleKey: ScheduleStanding] = [:]
    private var running: [ScheduleKey: RunHandle] = [:]
    private var runCounter: UInt64 = 0
    private var tickerTask: Task<Void, Never>?
    
    // MARK: - Initializer
    init(
        workflows: WorkflowReader,
        store: ScheduleStore,
        ledger: FireLedger,
        runner: WorkflowRunner,
        tickIntervalSeconds: Int = 5
    ) {
        self.workflows = workflows
        self.store = store
        self.ledger = ledger
        self.runner = runner
        self.tickIntervalSeconds = tickIntervalSeconds
    }
    
    // MARK: - Public
    func start() async {
        await stop()
        
        var pause = Duration.seconds(tickIntervalSeconds)
        
        tickerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: pause)
                
                if Task.isCancelled { return }
                
                await self?.tick()
                
                guard let next = await self?.pauseBeforeNextTick() else { return }
                
                pause = next
            }
        }
    }
    
    func stop() async {
        tickerTask?.cancel()
        
        for (_, handle) in running { handle.task.cancel() }
    }
    
    /// Waits until every fire has closed its slot, which one that waits for a
    /// run does once that run is over. A tick that was under way as the
    /// scheduler stopped may still fire, so it goes first.
    func drain() async {
        await tickerTask?.value
        
        for handle in Array(running.values) { await handle.task.value }
    }
    
    /// Reads the schedules again, with those the files of settings write, and
    /// answers what that changed.
    @discardableResult
    func reload(with declared: DeclaredSchedules) async -> ScheduleStore.Change {
        let change = await store.reload(with: declared)
        
        for key in change.renewed {
            do {
                try await ledger.clear(key)
            } catch {
                FileHandle.standardError.write(Data(
                    "forge: the record of schedule '\(key.text)', of another under its id, was not cleared: \(error)\n".utf8))
            }
        }
        
        return change
    }
    
    /// Makes the schedule, enabled, as of the moment its trigger was read at.
    /// What was kept of another that had the id is none of this one's.
    func create(_ schedule: Schedule, at moment: Date) async throws {
        try await store.requireFree(schedule.id)
        try await ledger.clear(schedule.key)
        try await store.create(schedule, at: moment)
    }
    
    func setEnabled(id: String, enabled: Bool, authorizedWorkflow: String) async throws {
        try await store.setEnabled(id: id, enabled: enabled, authorizedWorkflow: authorizedWorkflow)
    }
    
    /// Takes the schedule away, and what was kept of it.
    func delete(id: String, authorizedWorkflow: String) async throws {
        try await store.delete(id: id, authorizedWorkflow: authorizedWorkflow)
        try await ledger.clear(ScheduleKey(id))
    }
    
    func tickOnce() async {
        await tick()
    }
    
    // MARK: - Private
    /// Until the next slot is due, or the tick interval where none is sooner.
    /// A slot already due is one the last tick could not fire or that came due
    /// as it ran, tried again a second on.
    private func pauseBeforeNextTick() -> Duration {
        let interval = Double(tickIntervalSeconds)
        
        guard let due = nextFire.values.min() else { return .seconds(interval) }
        
        let wait = due.timeIntervalSinceNow
        
        return .seconds(min(wait > 0 ? wait : 1, interval))
    }
    
    private func tick() async {
        let snapshot = await store.snapshot()
        let entries = snapshot.entries
        let now = Date()
        let ledgerMap = await ledger.snapshot()
        
        for entry in entries {
            let schedule = entry.schedule
            let key = schedule.key
            
            if let record = ledgerMap[key], record.state == .closed(.launched), record.isOfOnlySlot(of: schedule.trigger) {
                do {
                    if try await store.deleteSpent(entry) { try await ledger.clear(key) }
                } catch {
                    FileHandle.standardError.write(Data(
                        "forge: schedule '\(schedule.id)' has fired for the only time and was not deleted: \(error)\n".utf8))
                }
                
                continue
            }
            
            guard entry.standing.isEnabled else { continue }
            
            if seenStandings[key] != entry.standing {
                seenStandings[key] = entry.standing
                nextFire[key] = schedule.trigger.nextFire(
                    after: ledgerMap[key]?.attemptedSlot,
                    countingFrom: entry.standing.countsFrom
                )
            }
            
            guard let due = nextFire[key], due <= now else { continue }
            
            let fireAnchor: Date
            let nextSlot: Date?
            
            if var next = schedule.trigger.advance(after: due) {
                var lastConsumed = due
                
                while next <= now, let following = schedule.trigger.advance(after: next) {
                    lastConsumed = next
                    next = following
                }
                
                fireAnchor = lastConsumed
                nextSlot = next
            } else {
                fireAnchor = due
                nextSlot = nil
            }
            
            do {
                try await ledger.recordAttempt(of: key, slot: fireAnchor)
            } catch {
                FileHandle.standardError.write(Data(
                    "forge: schedule '\(schedule.id)' fire-ledger persist failed, deferring fire: \(error)\n".utf8))
                
                continue
            }
            
            // Deleting a schedule clears its record after its file is gone, so
            // one deleted since the snapshot leaves the record just written.
            guard await store.isKept(entry) else {
                do {
                    try await ledger.clear(key)
                } catch {
                    FileHandle.standardError.write(Data(
                        "forge: schedule '\(schedule.id)' deleted as it fired, and its record was not cleared: \(error)\n".utf8))
                }
                
                continue
            }
            
            nextFire[key] = nextSlot
            
            await fire(schedule, slot: fireAnchor)
        }
        
        let firing = Set(entries.filter(\.standing.isEnabled).map(\.schedule.key))
        nextFire = nextFire.filter { key, _ in firing.contains(key) }
        seenStandings = seenStandings.filter { key, _ in firing.contains(key) }
        
        guard snapshot.isComplete else { return }
        
        do {
            try await ledger.prune(keeping: snapshot.known)
        } catch {
            FileHandle.standardError.write(Data(
                "forge: fire-ledger prune failed: \(error)\n".utf8))
        }
    }
    
    private func fire(_ schedule: Schedule, slot: Date) async {
        let prior = running[schedule.key]
        
        if prior != nil, schedule.concurrency == .skip {
            await Log.shared.append(
                "schedule.skipped",
                LogPayload([
                    "schedule_id": schedule.id,
                    "workflow":   schedule.workflow,
                    "reason":     "previous still running"
                ]),
                category: "schedule"
            )
            await ledger.close(schedule.key, slot: slot, .skipped)
            
            return
        }
        
        let target: Workflow
        
        switch await Self.resolveFireTarget(
            schedule,
            workflows: workflows,
            policyStore: runner.policyStore
        ) {
        case let .resolved(resolved):
            target = resolved
        
        case let .denied(reason, detail):
            await Self.denyFireSlot(
                ledger: ledger,
                schedule: schedule,
                slot: slot,
                reason: reason,
                detail: detail
            )
            
            return
        }
        
        if schedule.concurrency == .replace { prior?.task.cancel() }
        
        let priorTask = prior?.task
        let token = nextRunToken()
        let task = Task { [weak self, runner, ledger] in
            if let priorTask { _ = await priorTask.value }
            
            await Self.dispatchScheduled(
                target: target,
                schedule: schedule,
                slot: slot,
                runner: runner,
                ledger: ledger
            )
            await self?.finishRun(schedule.key, token: token)
        }
        
        running[schedule.key] = RunHandle(task: task, token: token)
    }
    
    private func finishRun(_ key: ScheduleKey, token: UInt64) {
        if running[key]?.token == token { running.removeValue(forKey: key) }
    }
    
    private func nextRunToken() -> UInt64 {
        runCounter &+= 1
        
        return runCounter
    }
    
    /// A fire is denied here when its slot can be known not to start a run: the
    /// target does not resolve, or the policy refuses it. The
    /// dispatch door enforces the policy again when the run is admitted, which
    /// of a fire that waits is at its turn.
    private static func resolveFireTarget(
        _ schedule: Schedule,
        workflows: WorkflowReader,
        policyStore: PolicyStore
    ) async -> FireResolution {
        let target: Workflow
        
        if let spec = schedule.spec {
            do {
                target = try await workflows.inline(spec)
            } catch {
                return .denied(reason: "spec_decode", detail: String(describing: error))
            }
        } else {
            do {
                target = try await workflows.workflow(at: schedule.workflow)
            } catch let missing as WorkflowNotFound {
                return .denied(reason: "workflow_missing", detail: missing.message)
            } catch {
                return .denied(reason: "workflow_invalid", detail: String(describing: error))
            }
        }
        
        do {
            try await DispatchAuthorization.requireDispatch(
                principal: schedule.grantee,
                workflow: target.path,
                policyStore: policyStore,
                context: "schedule"
            )
        } catch {
            return .denied(reason: "policy_denied", detail: String(describing: error))
        }
        
        return .resolved(target)
    }
    
    private static func denyFireSlot(
        ledger: FireLedger,
        schedule: Schedule,
        slot: Date,
        reason: String,
        detail: String
    ) async {
        await Log.shared.append(
            "schedule.denied",
            LogPayload([
                "schedule_id": schedule.id,
                "workflow":   schedule.workflow,
                "stage":      "resolve",
                "reason":     reason,
                "error":      detail
            ]),
            level: .error,
            category: "schedule"
        )
        await ledger.close(schedule.key, slot: slot, .denied(reason: reason))
    }
    
    /// The reason a refusal at the dispatch door closes a slot with.
    private static func reason(of refusal: any Error) -> String {
        switch refusal {
        case is RunCapExceeded: "run_cap_exceeded"
        case is DaemonShuttingDown: "daemon_shutting_down"
        case is PolicyDenied: "policy_denied"
        default: "dispatch_refused"
        }
    }
    
    /// Closes the slot by whether its run is admitted, and runs one that is to
    /// its end.
    private static func dispatchScheduled(
        target: Workflow,
        schedule: Schedule,
        slot: Date,
        runner: WorkflowRunner,
        ledger: FireLedger
    ) async {
        let id = schedule.id
        let principal = Principal.schedule(id)
        let runID = WorkflowRunner.newRunID()
        let admission: WorkflowRunner.Admission
        
        do {
            admission = try await runner.admit(
                target,
                inputs: try target.inputs(schedule.inputs ?? [:]),
                principal: principal,
                grantee: schedule.grantee,
                origin: .schedule(id),
                runID: runID,
                mode: .awaited
            )
        } catch {
            await Log.shared.append(
                "schedule.denied",
                LogPayload([
                    "schedule_id": id,
                    "workflow": target.path,
                    "run_id": runID,
                    "principal": principal,
                    "stage": "dispatch",
                    "error": String(describing: error)
                ]),
                level: .error,
                category: "schedule"
            )
            
            await ledger.close(schedule.key, slot: slot, .denied(reason: reason(of: error)))
            
            return
        }
        
        await Log.shared.append(
            "schedule.fired",
            LogPayload([
                "schedule_id": id,
                "workflow": target.path,
                "run_id": runID,
                "principal": principal
            ]),
            level: .info,
            category: "schedule"
        )
        await ledger.close(schedule.key, slot: slot, .launched)
        
        _ = await runner.run(admission)
    }
}
