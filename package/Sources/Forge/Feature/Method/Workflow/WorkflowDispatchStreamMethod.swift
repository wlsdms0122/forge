//
//  WorkflowDispatchStreamMethod.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct WorkflowDispatchStreamMethod: Sendable {
    // MARK: - Property
    let dispatchMethod: WorkflowDispatchMethod
    let eventBus: WorkflowEventBus
    /// How many bytes of events may wait for the reader.
    let limit: Int
    
    // MARK: - Initializer
    init(
        dispatchMethod: WorkflowDispatchMethod,
        eventBus: WorkflowEventBus,
        limit: Int = WorkflowEventQueue.defaultLimit
    ) {
        self.dispatchMethod = dispatchMethod
        self.eventBus = eventBus
        self.limit = limit
    }
    
    // MARK: - Public
    func handle(
        _ request: RPCRequest,
        claims: TokenClaims,
        sink: any EventSink
    ) async throws {
        let prepared = try await dispatchMethod.prepare(request, claims: claims)
        
        let admission = try await dispatchMethod.admit(prepared, mode: .awaited)
        let (token, events) = await eventBus.follow(
            RunSubtree(of: prepared.runID, rootID: prepared.effectiveRootID),
            limit: limit
        ) {
            Task { await Self.disconnect(sink, from: prepared.runID) }
        }
        
        let runner = dispatchMethod.runner
        let eventBusLocal = eventBus
        let runTask = Task<Result<JSONValue, Error>, Never> {
            let result: Result<JSONValue, Error>
            
            do {
                result = .success(try await runner.run(admission).jsonValue)
            } catch {
                result = .failure(error)
                
                await Log.shared.append(
                    "dispatch.failed",
                    LogPayload([
                        "workflow":    prepared.workflow.path,
                        "run_id": prepared.runID,
                        "principal":   prepared.principal,
                        "error":       String(describing: error)
                    ]),
                    level: .error,
                    category: "workflow"
                )
            }
            
            await eventBusLocal.unsubscribe(token)
            
            return result
        }
        
        let acknowledgement: JSONValue = [
            "id": .string(request.id),
            "result": [
                "run_id": .string(prepared.runID),
                "path":        .string(prepared.workflow.path),
                "status":      "streaming"
            ]
        ]
        
        // The run goes by now, so a reader that has not read the answers before
        // this one does not hold it up.
        await sink.emit(acknowledgement)
        
        while let entry = await events.next() {
            var line = entry.event.fields
            line["kind"] = "workflow.event"
            
            if entry.placement == .unawaited { line["unawaited"] = true }
            
            await sink.emit(.object(line))
        }
        
        // The run goes on with no one to tell its result to.
        if Task.isCancelled || events.isOverflowed {
            await eventBus.unsubscribe(token)
            
            return
        }
        
        let resultValue: JSONValue
        
        switch await runTask.value {
        case let .success(result):
            resultValue = result
        
        case let .failure(error):
            resultValue = [
                "run_id": .string(prepared.runID),
                "path":        .string(prepared.workflow.path),
                "status":      "failed",
                "error":       ErrorObject(error).jsonValue
            ]
        }
        
        let resultFrame: JSONValue = ["kind": "workflow.result", "result": resultValue]
        
        await sink.emit(resultFrame)
    }
    
    // MARK: - Private
    /// The reader fell behind by more than may wait for it. It learns of that
    /// by the connection closing.
    private static func disconnect(_ sink: any EventSink, from runID: String) async {
        await sink.disconnect()
        await Log.shared.append(
            "dispatch.stream_overflowed",
            LogPayload(["run_id": runID]),
            level: .warn,
            category: "workflow"
        )
    }
}
