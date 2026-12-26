//
//  WorkflowPool.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

actor WorkflowPool {
    enum RunState: Sendable, Equatable {
        struct End: Sendable, Equatable {
            // MARK: - Property
            let date: Date
            let durationMs: Int
            /// Nil for a run that returned.
            let failure: ErrorObject?
            
            // MARK: - Initializer
            // MARK: - Public
            // MARK: - Private
        }
        
        case queued
        case running
        case cancelling
        case ended(End)
        
        // MARK: - Property
        var name: String {
            switch self {
            case .queued: "queued"
            case .running: "running"
            case .cancelling: "cancelling"
            case .ended: "ended"
            }
        }
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    struct RunInfo: Sendable {
        // MARK: - Property
        let runID: String
        let workflowName: String
        let rootID: String
        let parentRunID: String?
        /// The runs above this one that the pool knew as this one was
        /// registered, the parent last.
        let ancestors: [String]
        let origin: DispatchOrigin
        let principal: String
        let mode: DispatchMode
        
        var state: RunState
        
        let enqueuedAt: Date
        let enqueuedInstant: ContinuousClock.Instant
        
        var startedAt: Date?
        var heldSlots: Int
        
        var isEnded: Bool {
            guard case .ended = state else { return false }
            
            return true
        }
        
        /// The run as the wire tells it.
        var fields: [String: JSONValue] {
            var fields: [String: JSONValue] = [
                "run_id": .string(runID),
                "workflow_name": .string(workflowName),
                "state": .string(state.name),
                "origin": origin.jsonValue,
                "principal": .string(principal),
                "root_id": .string(rootID),
                "async": .bool(mode.isUnawaited),
                "enqueued_at": .int(Int(enqueuedAt.timeIntervalSince1970))
            ]
            
            if let parentRunID { fields["parent_run_id"] = .string(parentRunID) }
            if let startedAt { fields["started_at"] = .int(Int(startedAt.timeIntervalSince1970)) }
            
            if case let .ended(end) = state {
                fields["ended_at"] = .int(Int(end.date.timeIntervalSince1970))
                fields["duration_ms"] = .int(end.durationMs)
                fields["status"] = end.failure == nil ? "ok" : "failed"
                
                if let failure = end.failure { fields["error"] = failure.jsonValue }
            }
            
            return fields
        }
        
        // MARK: - Initializer
        // MARK: - Public
        /// Whether this run is the one of the id or one below it.
        func isWithin(_ runID: String) -> Bool {
            self.runID == runID || ancestors.contains(runID)
        }
        
        // MARK: - Private
    }
    
    struct Watch: Sendable {
        // MARK: - Property
        let id: UInt64
        /// The runs as the watch began, the active ones and the ended ones the
        /// pool keeps, oldest first.
        let runs: [RunInfo]
        /// Wakes the watcher to take what `nextChange(of:)` has for it. It ends
        /// where the pool has forgotten an end the watcher did not take.
        let changes: AsyncStream<Void>
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    struct HealthSnapshot: Sendable {
        struct WaiterWait: Sendable {
            // MARK: - Property
            let runID: String
            let waitedMs: Int
            
            // MARK: - Initializer
            // MARK: - Public
            // MARK: - Private
        }
        
        struct RunAge: Sendable {
            // MARK: - Property
            let runID: String
            let workflowName: String
            let state: String
            let ageMs: Int
            
            // MARK: - Initializer
            // MARK: - Public
            // MARK: - Private
        }
        
        struct Tree: Sendable {
            // MARK: - Property
            let rootID: String
            let count: Int
            let names: [String: Int]
            
            // MARK: - Initializer
            // MARK: - Public
            // MARK: - Private
        }
        
        // MARK: - Property
        let slotsMax: Int
        let slotsFree: Int
        let waiters: [WaiterWait]
        let activeRuns: Int
        let runCap: Int
        let refusedRuns: Int
        // Every active run, oldest first.
        let oldestRuns: [RunAge]
        // Every run tree, largest first.
        let trees: [Tree]
        let dispatchesLast60s: Int
        let refusedLast60s: Int
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    private struct Waiter {
        // MARK: - Property
        let id: UInt64
        let runID: String
        let enqueuedInstant: ContinuousClock.Instant
        let continuation: CheckedContinuation<Void, Error>
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    private struct CancelWaiter {
        // MARK: - Property
        let id: UInt64
        let continuation: CheckedContinuation<Void, Never>
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    private struct RunningWaiter {
        // MARK: - Property
        let id: UInt64
        let continuation: CheckedContinuation<Void, Never>
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    private struct Watcher {
        // MARK: - Property
        /// The run whose tree is watched, or nil for every run.
        let scope: String?
        let wake: AsyncStream<Void>.Continuation
        
        /// The runs that changed since the watcher took them, the last to
        /// change last. A run's state is read as it is taken.
        var changed: [String] = []
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    /// The last runs that ended.
    private struct EndedRuns {
        // MARK: - Property
        private static let capacity = 1_024
        
        private var runs: [String: RunInfo] = [:]
        private var order: [String] = []
        
        var values: Dictionary<String, RunInfo>.Values { runs.values }
        
        // MARK: - Initializer
        // MARK: - Public
        subscript(runID: String) -> RunInfo? { runs[runID] }
        
        /// Keeps the run, and answers the id of the one forgotten for it.
        mutating func append(_ run: RunInfo) -> String? {
            runs[run.runID] = run
            order.append(run.runID)
            
            guard order.count > Self.capacity else { return nil }
            
            let forgotten = order.removeFirst()
            runs.removeValue(forKey: forgotten)
            
            return forgotten
        }
        
        // MARK: - Private
    }
    
    // MARK: - Property
    private static let failureMessageCap = 300
    private static let recentRingCap = 512
    private static let recentWindow: Duration = .seconds(60)
    
    private var maximumConcurrentSteps: Int
    private var maximumActiveRuns: Int
    
    private var shuttingDown = false
    /// The slots steps hold, more than the maximum where that came down under them.
    private var takenSlots = 0
    private var refusedRuns: Int = 0
    private var recentRefusals: [ContinuousClock.Instant] = []
    private var recentDispatches: [ContinuousClock.Instant] = []
    private var waiters: [Waiter] = []
    private var stepWaiterSequence: UInt64 = 0
    private var runs: [String: RunInfo] = [:]
    /// Apart from `runs`, which the cap, the health and the drain count.
    private var endedRuns = EndedRuns()
    private var cancelled: Set<String> = []
    private var cancelWaiters: [String: [CancelWaiter]] = [:]
    private var cancelWaiterSequence: UInt64 = 0
    private var runningWaiters: [String: [RunningWaiter]] = [:]
    private var runningWaiterSequence: UInt64 = 0
    private var watchers: [UInt64: Watcher] = [:]
    private var watcherSequence: UInt64 = 0
    
    var configuredSlots: Int { maximumConcurrentSteps }
    
    var freeSlots: Int { max(0, maximumConcurrentSteps - takenSlots) }
    
    var queuedWaiters: Int { waiters.count }
    
    var watcherCount: Int { watchers.count }
    
    // MARK: - Initializer
    init(maximumConcurrentSteps: Int, maximumActiveRuns: Int = 256) {
        assert(
            maximumConcurrentSteps > 0,
            "maximumConcurrentSteps must be > 0, got \(maximumConcurrentSteps)"
        )
        assert(maximumActiveRuns > 0, "maximumActiveRuns must be > 0, got \(maximumActiveRuns)")
        
        self.maximumConcurrentSteps = maximumConcurrentSteps
        self.maximumActiveRuns = maximumActiveRuns
    }
    
    // MARK: - Public
    /// Puts other maximums in force. Nothing that holds a slot or is registered
    /// loses it: a step waits until fewer slots are held than the maximum, and
    /// a run registered from here on is held to the new cap.
    func resize(maximumConcurrentSteps: Int, maximumActiveRuns: Int) {
        self.maximumConcurrentSteps = maximumConcurrentSteps
        self.maximumActiveRuns = maximumActiveRuns
        
        grantFreeSlots()
    }
    
    func beginShutdown() {
        shuttingDown = true
    }
    
    func drain(
        graceSeconds: Double = Subprocess.terminationGraceSeconds + 1
    ) async -> [RunInfo] {
        for info in snapshot() { cancel(runID: info.runID) }
        
        let deadline = ContinuousClock.now + .seconds(graceSeconds)
        
        while ContinuousClock.now < deadline {
            if runs.isEmpty { return [] }
            
            try? await Task.sleep(for: .milliseconds(100))
        }
        
        return snapshot()
    }
    
    func workflowName(of runID: String) -> String? {
        runs[runID]?.workflowName
    }
    
    func register(
        runID: String,
        workflowName: String,
        rootID: String,
        parentRunID: String?,
        origin: DispatchOrigin,
        principal: String,
        mode: DispatchMode,
        at date: Date = Date()
    ) throws {
        guard !shuttingDown else {
            throw DaemonShuttingDown("register: daemon is draining for shutdown: no new runs")
        }
        
        if runs[runID] != nil { return }
        
        guard runs.count < maximumActiveRuns else {
            refusedRuns += 1
            recentRefusals.append(ContinuousClock.now)
            
            if recentRefusals.count > Self.recentRingCap {
                recentRefusals.removeFirst(recentRefusals.count - Self.recentRingCap)
            }
            
            let trees = topTrees(limit: 3)
                .map { tree in "\(tree.rootID)=\(tree.count)" }
                .joined(separator: ", ")
            
            throw RunCapExceeded(
                "register: active run cap (\(maximumActiveRuns)) reached, "
                    + "top trees by active runs: [\(trees)]"
            )
        }
        
        runs[runID] = RunInfo(
            runID: runID,
            workflowName: workflowName,
            rootID: rootID,
            parentRunID: parentRunID,
            ancestors: lineage(from: parentRunID),
            origin: origin,
            principal: principal,
            mode: mode,
            state: .queued,
            enqueuedAt: date,
            enqueuedInstant: ContinuousClock.now,
            startedAt: nil,
            heldSlots: 0
        )
        
        noteChange(of: runID)
        
        recentDispatches.append(ContinuousClock.now)
        
        if recentDispatches.count > Self.recentRingCap {
            recentDispatches.removeFirst(recentDispatches.count - Self.recentRingCap)
        }
    }
    
    /// Takes a run that is over out of the active ones and keeps how it ended.
    func unregister(runID: String, durationMs: Int, failure: ErrorObject?) {
        if var info = runs.removeValue(forKey: runID) {
            info.state = .ended(RunState.End(
                date: Date(),
                durationMs: durationMs,
                failure: failure.map { failure in
                    ErrorObject(
                        type: failure.type,
                        message: String(failure.message.prefix(Self.failureMessageCap)),
                        details: [:]
                    )
                }
            ))
            
            if let forgotten = endedRuns.append(info) { endWatches(missing: forgotten) }
            
            noteChange(of: runID)
        }
        
        cancelled.remove(runID)
        
        var remaining: [Waiter] = []
        
        for waiter in waiters {
            if waiter.runID == runID {
                waiter.continuation.resume(throwing: CancellationError())
            } else {
                remaining.append(waiter)
            }
        }
        
        waiters = remaining
        
        for waiter in cancelWaiters.removeValue(forKey: runID) ?? [] {
            waiter.continuation.resume()
        }
        
        for waiter in runningWaiters.removeValue(forKey: runID) ?? [] {
            waiter.continuation.resume()
        }
    }
    
    func acquireStepSlot(runID: String) async throws {
        if Task.isCancelled || cancelled.contains(runID) {
            throw CancellationError()
        }
        
        if freeSlots > 0 && waiters.isEmpty {
            takenSlots += 1
            runs[runID]?.heldSlots += 1
            
            return
        }
        
        let id = stepWaiterSequence
        stepWaiterSequence &+= 1
        
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<Void, Error>) in
                if Task.isCancelled || cancelled.contains(runID) {
                    continuation.resume(throwing: CancellationError())
                } else {
                    waiters.append(
                        Waiter(
                            id: id,
                            runID: runID,
                            enqueuedInstant: ContinuousClock.now,
                            continuation: continuation
                        )
                    )
                }
            }
        } onCancel: {
            Task { await self.cancelStepWaiter(id: id) }
        }
        
        runs[runID]?.heldSlots += 1
    }
    
    func releaseStepSlot(runID: String) {
        if var info = runs[runID] {
            if info.heldSlots > 0 { info.heldSlots -= 1 }
            
            runs[runID] = info
        }
        
        takenSlots -= 1
        
        grantFreeSlots()
    }
    
    /// A run is running from the start of its body, whether or not a step of it
    /// holds a slot. One cancelled before that starts as cancelling.
    func markStarted(runID: String) {
        guard var info = runs[runID], info.startedAt == nil else { return }
        
        let isQueued = info.state == .queued
        
        if isQueued { info.state = .running }
        
        info.startedAt = Date()
        runs[runID] = info
        
        noteChange(of: runID)
        
        guard isQueued else { return }
        
        for waiter in runningWaiters.removeValue(forKey: runID) ?? [] {
            waiter.continuation.resume()
        }
    }
    
    @discardableResult
    func cancel(runID: String) -> Bool {
        guard var info = runs[runID] else { return false }
        
        cancelled.insert(runID)
        
        if info.state != .cancelling {
            info.state = .cancelling
            runs[runID] = info
            
            noteChange(of: runID)
        }
        
        var remaining: [Waiter] = []
        
        for waiter in waiters {
            if waiter.runID == runID {
                waiter.continuation.resume(throwing: CancellationError())
            } else {
                remaining.append(waiter)
            }
        }
        
        waiters = remaining
        
        for waiter in cancelWaiters.removeValue(forKey: runID) ?? [] {
            waiter.continuation.resume()
        }
        
        return true
    }
    
    func awaitCancellation(runID: String) async {
        if cancelled.contains(runID) { return }
        
        let id = cancelWaiterSequence
        cancelWaiterSequence &+= 1
        
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                if cancelled.contains(runID) {
                    continuation.resume()
                } else {
                    cancelWaiters[runID, default: []].append(
                        CancelWaiter(id: id, continuation: continuation)
                    )
                }
            }
        } onCancel: {
            Task { await self.dropCancelWaiter(runID: runID, id: id) }
        }
    }
    
    func awaitRunning(runID: String) async {
        if runs[runID]?.state == .running { return }
        
        let id = runningWaiterSequence
        runningWaiterSequence &+= 1
        
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                if runs[runID]?.state == .running {
                    continuation.resume()
                } else {
                    runningWaiters[runID, default: []].append(
                        RunningWaiter(id: id, continuation: continuation)
                    )
                }
            }
        } onCancel: {
            Task { await self.dropRunningWaiter(runID: runID, id: id) }
        }
    }
    
    func isCancelled(runID: String) -> Bool {
        cancelled.contains(runID)
    }
    
    func health(now: ContinuousClock.Instant = ContinuousClock.now) -> HealthSnapshot {
        func elapsedMs(_ since: ContinuousClock.Instant) -> Int {
            Int((now - since) / .milliseconds(1))
        }
        
        let waiterWaits = waiters.map { waiter in
            HealthSnapshot.WaiterWait(
                runID: waiter.runID,
                waitedMs: elapsedMs(waiter.enqueuedInstant)
            )
        }
        let ages = runs.values
            .sorted { left, right in left.enqueuedInstant < right.enqueuedInstant }
            .map { info in
                HealthSnapshot.RunAge(
                    runID: info.runID,
                    workflowName: info.workflowName,
                    state: info.state.name,
                    ageMs: elapsedMs(info.enqueuedInstant)
                )
            }
        
        var nameCounts: [String: [String: Int]] = [:]
        
        for info in runs.values {
            nameCounts[info.rootID, default: [:]][info.workflowName, default: 0] += 1
        }
        
        let trees = nameCounts
            .map { rootID, names in
                (rootID: rootID, names: names, count: names.values.reduce(0, +))
            }
            .sorted { left, right in left.count > right.count }
            .map { tree in
                HealthSnapshot.Tree(rootID: tree.rootID, count: tree.count, names: tree.names)
            }
        
        let rate = recentDispatches
            .filter { instant in (now - instant) <= Self.recentWindow }
            .count
        let refusedRate = recentRefusals
            .filter { instant in (now - instant) <= Self.recentWindow }
            .count
        
        return HealthSnapshot(
            slotsMax: maximumConcurrentSteps,
            slotsFree: freeSlots,
            waiters: waiterWaits,
            activeRuns: runs.count,
            runCap: maximumActiveRuns,
            refusedRuns: refusedRuns,
            oldestRuns: ages,
            trees: trees,
            dispatchesLast60s: rate,
            refusedLast60s: refusedRate
        )
    }
    
    func snapshot() -> [RunInfo] {
        runs.values.sorted { left, right in left.enqueuedInstant < right.enqueuedInstant }
    }
    
    /// The active run of the id, or the ended one while the pool keeps it.
    func run(_ runID: String) -> RunInfo? {
        runs[runID] ?? endedRuns[runID]
    }
    
    /// Begins a watch of the run and those below it, or of every run. The runs
    /// it answers and the changes that follow leave no gap between them.
    func watch(within scope: String?) -> Watch {
        let id = watcherSequence
        watcherSequence &+= 1
        
        let (changes, wake) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let watcher = Watcher(scope: scope, wake: wake)
        watchers[id] = watcher
        
        let known = Array(endedRuns.values) + Array(runs.values)
        
        return Watch(
            id: id,
            runs: known
                .filter { info in scope.map(info.isWithin) ?? true }
                .sorted { left, right in left.enqueuedInstant < right.enqueuedInstant },
            changes: changes
        )
    }
    
    /// The next run that changed since the watcher took it, as it stands now.
    func nextChange(of watchID: UInt64) -> RunInfo? {
        guard let changed = watchers[watchID]?.changed, !changed.isEmpty else { return nil }
        
        watchers[watchID]?.changed.removeFirst()
        
        return run(changed[0])
    }
    
    func unwatch(_ watchID: UInt64) {
        watchers.removeValue(forKey: watchID)?.wake.finish()
    }
    
    // MARK: - Private
    private func noteChange(of runID: String) {
        guard let info = run(runID) else { return }
        
        for (id, watcher) in watchers where watcher.scope.map(info.isWithin) ?? true {
            // Moved behind the others, so a run that awaited another is told
            // of after it.
            watchers[id]?.changed.removeAll { changed in changed == runID }
            watchers[id]?.changed.append(runID)
            watcher.wake.yield()
        }
    }
    
    /// The ancestors of a run under the parent. One the pool has forgotten is
    /// left out, so a chain of runs that each start the next stays bounded.
    private func lineage(from parentRunID: String?) -> [String] {
        guard let parentRunID else { return [] }
        
        let above = run(parentRunID)?.ancestors ?? []
        
        return above.filter { ancestor in run(ancestor) != nil } + [parentRunID]
    }
    
    /// Ends the watches of whoever had not taken the end of the forgotten run.
    private func endWatches(missing forgotten: String) {
        for (id, watcher) in watchers where watcher.changed.contains(forgotten) {
            unwatch(id)
        }
    }
    
    /// Hands the free slots to the steps that wait, in the order they came.
    private func grantFreeSlots() {
        while freeSlots > 0, !waiters.isEmpty {
            takenSlots += 1
            waiters.removeFirst().continuation.resume()
        }
    }
    
    private func topTrees(limit: Int) -> [(rootID: String, count: Int)] {
        var counts: [String: Int] = [:]
        
        for info in runs.values { counts[info.rootID, default: 0] += 1 }
        
        return counts
            .sorted { left, right in left.value > right.value }
            .prefix(limit)
            .map { entry in (rootID: entry.key, count: entry.value) }
    }
    
    private func cancelStepWaiter(id: UInt64) {
        guard let index = waiters.firstIndex(where: { waiter in waiter.id == id }) else { return }
        
        let waiter = waiters.remove(at: index)
        waiter.continuation.resume(throwing: CancellationError())
    }
    
    private func dropCancelWaiter(runID: String, id: UInt64) {
        guard
            var pending = cancelWaiters[runID],
            let index = pending.firstIndex(where: { waiter in waiter.id == id })
        else {
            return
        }
        
        let waiter = pending.remove(at: index)
        cancelWaiters[runID] = pending.isEmpty ? nil : pending
        waiter.continuation.resume()
    }
    
    private func dropRunningWaiter(runID: String, id: UInt64) {
        guard
            var pending = runningWaiters[runID],
            let index = pending.firstIndex(where: { waiter in waiter.id == id })
        else {
            return
        }
        
        let waiter = pending.remove(at: index)
        runningWaiters[runID] = pending.isEmpty ? nil : pending
        waiter.continuation.resume()
    }
}
