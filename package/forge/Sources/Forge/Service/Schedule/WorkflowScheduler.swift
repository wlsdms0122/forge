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
    
    /// What a schedule's slots are counted by: another one counts them anew.
    private struct SlotBasis: Equatable {
        // MARK: - Property
        let trigger: Trigger
        let created: Date
        let enabledAt: Date?
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    static let pendingCloseGraceSeconds: TimeInterval = 60
    
    let workflows: WorkflowReader
    let store: ScheduleStore
    let ledger: FireLedger
    let runner: WorkflowRunner
    let tickIntervalSeconds: Int
    
    private var nextFire: [String: Date] = [:]
    private var seenBasis: [String: SlotBasis] = [:]
    private var running: [String: RunHandle] = [:]
    /// The fires of schedules that fire once, which no later fire waits for.
    private var onceFires: [UInt64: Task<Void, Never>] = [:]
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
        for task in Array(onceFires.values) { await task.value }
    }
    
    /// Puts the schedules the files of settings write in force, and answers the
    /// ids of those that changed.
    @discardableResult
    func declare(_ declared: DeclaredSchedules) async -> [String] {
        let change = await store.declare(declared)
        
        for id in change.renewed {
            do {
                try await ledger.clear(id: id)
            } catch {
                FileHandle.standardError.write(Data(
                    "forge: the record of schedule '\(id)', of another under its id, was not cleared: \(error)\n".utf8))
            }
        }
        
        return change.changed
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
        let snapshot = await store.tickSnapshot()
        let entries = snapshot.entries
        let now = Date()
        let ledgerMap = await ledger.snapshot()
        
        for entry in entries {
            let schedule = entry.schedule
            
            if !schedule.enabled {
                nextFire.removeValue(forKey: schedule.id)
                seenBasis.removeValue(forKey: schedule.id)
                
                continue
            }
            
            let basis = SlotBasis(trigger: schedule.trigger, created: entry.mtime, enabledAt: entry.enabledAt)
            
            if seenBasis[schedule.id] != basis {
                seenBasis[schedule.id] = basis
                nextFire[schedule.id] = schedule.trigger.nextFire(
                    after: ledgerMap[schedule.id]?.attemptedSlot,
                    created: entry.mtime,
                    enabledAt: entry.enabledAt
                )
            }
            
            if let record = ledgerMap[schedule.id], nextFire[schedule.id] == nil {
                if record.state == .pending {
                    if now.timeIntervalSince(record.recordedAt) < Self.pendingCloseGraceSeconds {
                        continue
                    }
                    
                    FileHandle.standardError.write(Data(
                        "forge: schedule '\(schedule.id)' attempt (recorded \(ISO8601.string(record.recordedAt))) never closed: a fire path leaked the observability contract; collecting\n".utf8))
                }
                
                // Only a one-shot known to have fired is spent for certain. The
                // others stay for their owner to see.
                switch record.state {
                case .closed(.denied), .unknown:
                    continue
                
                case .pending, .closed(.launched), .closed(.skipped):
                    break
                }
                
                do {
                    try await store.delete(id: schedule.id)
                    try await ledger.clear(id: schedule.id)
                } catch {
                    FileHandle.standardError.write(Data(
                        "forge: schedule '\(schedule.id)' spent-once GC failed: \(error)\n".utf8))
                }
                
                continue
            }
            
            guard let due = nextFire[schedule.id], due <= now else { continue }
            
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
            
            // A fire that waits for the run before it closes at its turn.
            if let previous = ledgerMap[schedule.id], previous.state == .pending, running[schedule.id] == nil {
                FileHandle.standardError.write(Data(
                    "forge: schedule '\(schedule.id)' previous attempt (recorded \(ISO8601.string(previous.recordedAt))) never closed: a fire path leaked the observability contract\n".utf8))
            }
            
            do {
                try await ledger.recordAttempt(id: schedule.id, slot: fireAnchor)
            } catch {
                FileHandle.standardError.write(Data(
                    "forge: schedule '\(schedule.id)' fire-ledger persist failed, deferring fire: \(error)\n".utf8))
                
                continue
            }
            
            // Deleting a schedule clears its record after its file is gone, so
            // one deleted since the snapshot leaves the record just written.
            guard await store.isKept(entry) else {
                do {
                    try await ledger.clear(id: schedule.id)
                } catch {
                    FileHandle.standardError.write(Data(
                        "forge: schedule '\(schedule.id)' deleted as it fired, and its record was not cleared: \(error)\n".utf8))
                }
                
                continue
            }
            
            if let nextSlot {
                nextFire[schedule.id] = nextSlot
                
                await fireRecurring(schedule, slot: fireAnchor)
            } else {
                nextFire.removeValue(forKey: schedule.id)
                fireOnce(schedule, slot: fireAnchor)
            }
        }
        
        guard snapshot.declarationsComplete else { return }
        
        let declared = snapshot.declaredIDs
        nextFire = nextFire.filter { element in declared.contains(element.key) }
        seenBasis = seenBasis.filter { element in declared.contains(element.key) }
        
        do {
            try await ledger.prune(liveIDs: declared)
        } catch {
            FileHandle.standardError.write(Data(
                "forge: fire-ledger prune failed: \(error)\n".utf8))
        }
    }
    
    private func fireRecurring(_ schedule: Schedule, slot: Date) async {
        let prior = running[schedule.id]
        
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
            await ledger.close(id: schedule.id, slot: slot, .skipped)
            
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
                scheduleID: schedule.id,
                slot: slot,
                workflow: schedule.workflow,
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
            await self?.finishRun(id: schedule.id, token: token)
        }
        
        running[schedule.id] = RunHandle(task: task, token: token)
    }
    
    private func finishRun(id: String, token: UInt64) {
        if running[id]?.token == token { running.removeValue(forKey: id) }
    }
    
    private func nextRunToken() -> UInt64 {
        runCounter &+= 1
        
        return runCounter
    }
    
    private func fireOnce(_ schedule: Schedule, slot: Date) {
        let token = nextRunToken()
        
        onceFires[token] = Task { [weak self, workflows, runner, ledger] in
            await Self.resolveAndDispatch(
                schedule,
                slot: slot,
                workflows: workflows,
                runner: runner,
                ledger: ledger
            )
            await self?.finishOnce(token)
        }
    }
    
    private func finishOnce(_ token: UInt64) {
        onceFires.removeValue(forKey: token)
    }
    
    private static func resolveAndDispatch(
        _ schedule: Schedule,
        slot: Date,
        workflows: WorkflowReader,
        runner: WorkflowRunner,
        ledger: FireLedger
    ) async {
        switch await resolveFireTarget(schedule, workflows: workflows, policyStore: runner.policyStore) {
        case let .resolved(target):
            await dispatchScheduled(
                target: target,
                schedule: schedule,
                slot: slot,
                runner: runner,
                ledger: ledger
            )
        
        case let .denied(reason, detail):
            await denyFireSlot(
                ledger: ledger,
                scheduleID: schedule.id,
                slot: slot,
                workflow: schedule.workflow,
                reason: reason,
                detail: detail
            )
        }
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
        scheduleID: String,
        slot: Date,
        workflow: String,
        reason: String,
        detail: String
    ) async {
        await Log.shared.append(
            "schedule.denied",
            LogPayload([
                "schedule_id": scheduleID,
                "workflow":   workflow,
                "stage":      "resolve",
                "reason":     reason,
                "error":      detail
            ]),
            level: .error,
            category: "schedule"
        )
        await ledger.close(id: scheduleID, slot: slot, .denied(reason: reason))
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
            
            await ledger.close(id: id, slot: slot, .denied(reason: reason(of: error)))
            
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
        await ledger.close(id: id, slot: slot, .launched)
        
        _ = await runner.run(admission)
    }
}
