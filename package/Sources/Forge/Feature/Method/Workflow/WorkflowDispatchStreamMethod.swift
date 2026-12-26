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
    
    // MARK: - Initializer
    init(dispatchMethod: WorkflowDispatchMethod, eventBus: WorkflowEventBus) {
        self.dispatchMethod = dispatchMethod
        self.eventBus = eventBus
    }
    
    // MARK: - Public
    func handle(
        _ request: RPCRequest,
        claims: TokenClaims,
        sink: any EventSink
    ) async throws {
        let prepared = try await dispatchMethod.prepare(request, claims: claims)
        
        let admission: Result<WorkflowRunner.Admission, any Error>
        
        // The policy refuses the call, and anything else the run, whose stream
        // ends with the refusal.
        do {
            admission = .success(try await dispatchMethod.admit(prepared, mode: .awaited))
        } catch let refusal as PolicyDenied {
            throw refusal
        } catch {
            admission = .failure(error)
        }
        
        let (token, stream) = await eventBus.subscribe()
        let expectedRoot = prepared.effectiveRootID
        
        let acknowledgement: JSONValue = [
            "id": .string(request.id),
            "result": [
                "run_id": .string(prepared.runID),
                "path":        .string(prepared.workflow.path),
                "status":      "streaming"
            ]
        ]
        
        await sink.emit(acknowledgement)
        
        let runner = dispatchMethod.runner
        let eventBusLocal = eventBus
        let runTask = Task<Result<JSONValue, Error>, Never> {
            let result: Result<JSONValue, Error>
            
            do {
                result = .success(try await runner.run(try admission.get()).jsonValue)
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
        
        var awaited: Set<String> = [prepared.runID]
        var unawaited: Set<String> = []
        
        for await event in stream {
            guard event.rootID == expectedRoot else { continue }
            
            let id = event.runID
            
            if !awaited.contains(id) && !unawaited.contains(id) {
                guard let parent = event.parentRunID,
                    awaited.contains(parent) || unawaited.contains(parent)
                else {
                    continue
                }
                
                if event.asyncDispatch || unawaited.contains(parent) {
                    unawaited.insert(id)
                } else {
                    awaited.insert(id)
                }
            }
            
            var line = event.fields
            line["kind"] = "workflow.event"
            
            if unawaited.contains(id) { line["unawaited"] = true }
            
            await sink.emit(.object(line))
        }
        
        if Task.isCancelled { return }
        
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
}
