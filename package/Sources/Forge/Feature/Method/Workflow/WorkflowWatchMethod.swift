//
//  WorkflowWatchMethod.swift
//  Forge
//
//  Created by JSilver on 12/26/26.
//

import Foundation

/// Tells the runs as they stand, and then each one whose state changes.
struct WorkflowWatchMethod: Sendable {
    // MARK: - Property
    let pool: WorkflowPool
    
    // MARK: - Initializer
    init(pool: WorkflowPool) {
        self.pool = pool
    }
    
    // MARK: - Public
    func handle(
        _ request: RPCRequest,
        claims: TokenClaims,
        sink: any EventSink
    ) async throws {
        let target = try target(of: request)
        let watch = await pool.watch(within: target ?? claims.runID)
        let targetRun = watch.runs.first { run in run.runID == target }
        
        if let ownRunID = claims.runID, let targetRun, !targetRun.isWithin(ownRunID) {
            await pool.unwatch(watch.id)
            
            throw ProtocolError(
                "workflow.watch: run '\(targetRun.runID)' is neither the token's run '\(ownRunID)' nor below it"
            )
        }
        
        // Without the run itself, the runs below it that are still known are
        // no answer about it.
        let runs = target == nil || targetRun != nil ? watch.runs : []
        
        await sink.emit([
            "id": .string(request.id),
            "result": ["runs": .array(runs.map { run in .object(run.fields) })]
        ])
        
        if target == nil || targetRun?.isEnded == false {
            await relay(watch, until: target, to: sink)
        }
        
        await pool.unwatch(watch.id)
    }
    
    // MARK: - Private
    private func target(of request: RPCRequest) throws -> String? {
        guard let field = request.params["run_id"] else { return nil }
        
        guard let runID = field.stringValue, !runID.isEmpty else {
            throw ProtocolError("workflow.watch: 'run_id' is a non-empty string")
        }
        
        return runID
    }
    
    /// Tells of each change, up to the end of the target where there is one.
    private func relay(_ watch: WorkflowPool.Watch, until target: String?, to sink: any EventSink) async {
        for await _ in watch.changes {
            while !Task.isCancelled, let run = await pool.nextChange(of: watch.id) {
                await sink.emit(["kind": "workflow.run", "run": .object(run.fields)])
                
                if run.runID == target, run.isEnded { return }
            }
        }
        
        // The pool ended the watch, so an end is missing from it. The reader
        // learns of that by the connection closing, and asks again.
        if !Task.isCancelled { await sink.close() }
    }
}
