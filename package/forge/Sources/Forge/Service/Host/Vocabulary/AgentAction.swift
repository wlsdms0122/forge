//
//  AgentAction.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation
import Warp

/// A single prompt turn against the agent session `invoke` opened.
struct AgentAction: ForgeAction {
    enum Parameters: Int, ParameterSet {
        case prompt
        case attachments
        
        // MARK: - Property
        var declared: Parameter {
            switch self {
            case .prompt:
                Parameter(name: "prompt", type: .string)
            
            case .attachments:
                Parameter(name: "attachments", type: .array(.string))
            }
        }
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    static let signature = Signature(
        of: Self.self,
        returns: .string,
        failing: .these([BackendNonzeroExit.type, BackendUnavailable.type]),
        isolation: .isolated
    )
    
    // MARK: - Initializer
    // MARK: - Public
    func act(_ invocation: Invocation<Self>, in environment: ForgeEnvironment) async throws -> Warp.Value {
        let prompt = ValueBridge.text(invocation[.prompt])
        var attachments: [Attachment] = []
        
        if case let .array(paths) = invocation[.attachments] {
            for path in paths.map(ValueBridge.text).map(environment.naming) {
                attachments.append(
                    Attachment(path: path, data: try await environment.capabilities.resources.data(path))
                )
            }
        }
        
        return .string(
            try await environment.capabilities.agent.send(
                prompt: prompt,
                attachments: attachments,
                slots: environment,
                onEvent: { event in await environment.bridge.tell(event, of: invocation) }
            )
        )
    }
    
    // MARK: - Private
}
