//
//  WorkflowDispatchMethod.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct WorkflowDispatchMethod: Sendable {
    struct Prepared: Sendable {
        // MARK: - Property
        let workflow: Workflow
        let inputs: [String: JSONValue]
        let principal: String
        let runID: String
        let origin: DispatchOrigin
        let rootID: String?
        let parentNodeID: String?
        let parentRunID: String?
        let parameters: [String: JSONValue]?
        let correlator: String?
        
        var effectiveRootID: String { rootID ?? runID }
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    let runner: WorkflowRunner
    let workflows: WorkflowReader
    let workRegistry: WorkRegistry
    
    // MARK: - Initializer
    init(
        runner: WorkflowRunner,
        workflows: WorkflowReader,
        workRegistry: WorkRegistry
    ) {
        self.runner = runner
        self.workflows = workflows
        self.workRegistry = workRegistry
    }
    
    // MARK: - Public
    func prepare(_ request: RPCRequest, claims: TokenClaims) async throws -> Prepared {
        let principal = claims.principal
        let record = try await workRegistry.requireLiveRecord(
            runID: claims.runID,
            context: "workflow.dispatch"
        )
        let workflow = try await resolveProgram(request.params)
        let inputs = request.params["inputs"]?.objectValue ?? [:]
        let runID = WorkflowRunner.newRunID()
        let rootID: String?
        let parentNodeID: String?
        let parentRunID: String?
        let correlator: String?
        let parameters: [String: JSONValue]?
        let origin: DispatchOrigin
        
        if let record {
            rootID      = record.rootID
            parentNodeID = record.nodeID
            parentRunID  = record.runID
            correlator   = record.correlator
            parameters   = record.parameters
            origin      = DispatchOrigin(kind: "workflow", id: record.runID)
        } else {
            let rootField = request.params["root"]
            rootID      = rootField?["root_id"]?.stringValue
            parentNodeID = rootField?["parent_id"]?.stringValue
            parentRunID  = nil
            correlator   = request.params["correlator"]?.stringValue
            parameters   = request.params["parameters"]?.objectValue
            
            if let originField = request.params["origin"],
                let kind = originField["kind"]?.stringValue {
                origin = DispatchOrigin(kind: kind, id: originField["id"]?.stringValue)
            } else {
                origin = .rpc
            }
        }
        
        return Prepared(
            workflow: workflow,
            inputs: inputs,
            principal: principal,
            runID: runID,
            origin: origin,
            rootID: rootID,
            parentNodeID: parentNodeID,
            parentRunID: parentRunID,
            parameters: parameters,
            correlator: correlator
        )
    }
    
    func admit(_ prepared: Prepared, mode: DispatchMode) async throws -> WorkflowRunner.Admission {
        try await runner.admit(
            prepared.workflow,
            inputs: try prepared.workflow.inputs(prepared.inputs),
            principal: prepared.principal,
            origin: prepared.origin,
            rootID: prepared.rootID,
            parentNodeID: prepared.parentNodeID,
            parentRunID: prepared.parentRunID,
            parameters: prepared.parameters,
            correlator: prepared.correlator,
            runID: prepared.runID,
            mode: mode
        )
    }
    
    func handle(_ request: RPCRequest, claims: TokenClaims) async throws -> JSONValue {
        let prepared = try await prepare(request, claims: claims)
        
        guard request.params["async"]?.boolValue ?? false else {
            return try await runner.run(try await admit(prepared, mode: .awaited)).jsonValue
        }
        
        let admission = try await admit(prepared, mode: .unawaited)
        let runner = runner
        
        Task.detached { await runner.run(admission) }
        
        return [
            "run_id": .string(admission.runID),
            "path": .string(prepared.workflow.path),
            "status": "running"
        ]
    }
    
    // MARK: - Private
    private func resolveProgram(
        _ parameters: [String: JSONValue]
    ) async throws -> Workflow {
        switch (parameters["path"], parameters["spec"]) {
        case let (nil, spec?):
            guard let spec = spec.objectValue else {
                throw ProtocolError("workflow.dispatch: 'spec' is an object")
            }
            
            do {
                return try await workflows.inline(spec)
            } catch {
                throw ProtocolError("workflow.dispatch: malformed 'spec': \(error)")
            }
        
        case let (path?, nil):
            guard let path = path.stringValue, !path.isEmpty else {
                throw ProtocolError("workflow.dispatch: 'path' is a non-empty string")
            }
            
            return try await workflows.workflow(at: path)
        
        case (.some, .some):
            throw ProtocolError("workflow.dispatch: 'path' and 'spec' are mutually exclusive; pass only one")
        
        case (nil, nil):
            throw ProtocolError("workflow.dispatch: one of 'spec' or 'path' is required")
        }
    }
}
