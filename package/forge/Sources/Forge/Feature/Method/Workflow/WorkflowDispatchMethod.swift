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
        let workflow = try await resolveProgram(request.fields)
        let inputs = try request.fields.object("inputs") ?? [:]
        let root = try root(of: request.fields)
        let requestedOrigin = try origin(of: request.fields)
        let requestedCorrelator = try request.fields.string("correlator")
        let requestedParameters = try request.fields.object("parameters")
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
            origin      = .workflow(record.runID)
        } else {
            rootID      = root?.id
            parentNodeID = root?.parentNodeID
            parentRunID  = nil
            correlator   = requestedCorrelator
            parameters   = requestedParameters
            origin      = requestedOrigin ?? .rpc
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
        let isAsync = try request.fields.bool("async") ?? false
        let prepared = try await prepare(request, claims: claims)
        
        guard isAsync else {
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
    private func origin(of fields: RPCObject) throws -> DispatchOrigin? {
        guard let origin = try fields.fields("origin") else { return nil }
        
        return DispatchOrigin(kind: try origin.requiredText("kind"), id: try origin.string("id"))
    }
    
    private func root(of fields: RPCObject) throws -> (id: String, parentNodeID: String?)? {
        guard let root = try fields.fields("root") else { return nil }
        
        return (try root.requiredText("root_id"), try root.string("parent_id"))
    }
    
    private func resolveProgram(_ fields: RPCObject) async throws -> Workflow {
        switch (fields["path"], fields["spec"]) {
        case (nil, _?):
            guard let spec = try? fields.object("spec") else {
                throw ProtocolError("workflow.dispatch: 'spec' is an object")
            }
            
            return try await workflows.inline(spec)
        
        case (_?, nil):
            guard let path = try? fields.text("path") else {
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
