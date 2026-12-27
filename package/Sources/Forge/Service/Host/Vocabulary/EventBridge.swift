//
//  EventBridge.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation
import Warp

// Publishes forge's steps on its event stream. A step is a call of a verb
// that reaches outside the program, from its native's start to its return or
// throw, and each such native announces its own (`ForgeAction`). The step is
// named by the statement that called the verb, and its action is the verb;
// a native a workflow calls directly is its own verb. Each call of a step is
// a node of its own under the node it runs in, so its events share one node
// id and what it opens hangs under it. Run-level framing
// (started/completed/failed) stays with whoever drives the executor.
struct EventBridge: Sendable {
    // MARK: - Property
    let runID: String
    let workflowName: String
    let verbs: Set<Name>
    let types: [Name: TypeDeclaration]
    let publish: @Sendable (WorkflowEvent) async -> Void
    
    // MARK: - Initializer
    init(
        runID: String,
        workflowName: String,
        verbs: Set<Name>,
        types: [Name: TypeDeclaration],
        publish: @escaping @Sendable (WorkflowEvent) async -> Void
    ) {
        self.runID = runID
        self.workflowName = workflowName
        self.verbs = verbs
        self.types = types
        self.publish = publish
    }
    
    // MARK: - Public
    /// The step of the verb this native runs for, around what `body` does.
    func step<P: NativeProcedure>(
        of invocation: Invocation<P>,
        _ body: () async throws -> Warp.Value
    ) async throws -> Warp.Value {
        try await LogContext.childNode {
            try await announce(invocation, around: body)
        }
    }
    
    /// What happened in the turn this native sent, as an event of the step
    /// around the task that tells it.
    func tell<P: NativeProcedure>(_ event: AgentTurnEvent, of invocation: Invocation<P>) async {
        let step = invocation.trace.call(sentFrom: verbs).statement.step
        
        switch event {
        case let .message(text):
            await publish(WorkflowEvent(
                kind: .agentMessage,
                runID: runID,
                workflowName: workflowName,
                stepID: step,
                text: text
            ))
        
        case let .toolStarted(use):
            var tool: [String: JSONValue] = [
                "id": .string(use.id),
                "name": .string(use.name),
                "input": use.input,
                "subagent": .bool(use.isSubagents)
            ]
            
            if let command = use.command { tool["command"] = .string(command) }
            
            await publish(WorkflowEvent(
                kind: .agentToolStarted,
                runID: runID,
                workflowName: workflowName,
                stepID: step,
                tool: tool
            ))
        
        case let .toolEnded(use, outcome):
            await publish(WorkflowEvent(
                kind: .agentToolEnded,
                runID: runID,
                workflowName: workflowName,
                stepID: step,
                output: .string(outcome.output),
                tool: ["id": .string(use.id), "name": .string(use.name)],
                status: outcome.status.rawValue
            ))
        
        case let .contextAdded(use, text):
            await publish(WorkflowEvent(
                kind: .agentContextAdded,
                runID: runID,
                workflowName: workflowName,
                stepID: step,
                text: text,
                tool: ["id": .string(use.id), "name": .string(use.name)]
            ))
        }
    }
    
    // MARK: - Private
    private func announce<P: NativeProcedure>(
        _ invocation: Invocation<P>,
        around body: () async throws -> Warp.Value
    ) async throws -> Warp.Value {
        let call = invocation.trace.call(sentFrom: verbs)
        let step = call.statement.step
        
        await publish(WorkflowEvent(
            kind: .stepStarted,
            runID: runID,
            workflowName: workflowName,
            stepID: step,
            action: (call.verb ?? invocation.selector).spelling
        ))
        
        do {
            let result = try await body()
            
            // The step's value goes on to the program whatever JSON can hold,
            // so its event carries the value where JSON holds it.
            await publish(WorkflowEvent(
                kind: .stepCompleted,
                runID: runID,
                workflowName: workflowName,
                stepID: step,
                output: try? ValueBridge.json(result, in: types)
            ))
            
            return result
        } catch {
            await publish(WorkflowEvent(
                kind: .stepFailed,
                runID: runID,
                workflowName: workflowName,
                stepID: step,
                errorType: ErrorObject(failure: error, in: types).type,
                errorMessage: Self.message(of: error, at: invocation.trace)
            ))
            
            throw error
        }
    }
    
    /// The failure's words after the trace of the statement that called the
    /// native, whatever the failure, unless it carries a trace of its own: the
    /// rounds of a loop and the pieces of a fan-out share one step and differ
    /// there.
    private static func message(of error: any Error, at trace: Trace) -> String {
        guard let refused = error as? any WarpError else { return "\(trace.rendered): \(error)" }
        guard refused.trace == nil else { return refused.description }
        
        return "\(trace.rendered): \(refused.message)"
    }
}
