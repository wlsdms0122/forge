//
//  AgentServing+Testing.swift
//  ForgeTests
//
//  Created by JSilver on 11/22/26.
//

@testable import Forge
import Foundation
import Warp

extension AgentServing {
    /// A session whose body returns a value of the language.
    func withSession(
        _ settings: AgentSessionSettings,
        lifecycle: AgentSessionLifecycle,
        body: @Sendable () async throws -> Warp.Value
    ) async throws -> Warp.Value {
        try await opened(settings, lifecycle: lifecycle, body: body)
    }
    
    /// A session whose invoke brings no hook.
    func withSession(
        _ settings: AgentSessionSettings,
        body: @Sendable () async throws -> Warp.Value
    ) async throws -> Warp.Value {
        try await withSession(settings, lifecycle: AgentSessionLifecycle(), body: body)
    }
    
    /// A turn outside any pool of step slots.
    func send(prompt: String, attachments: [Attachment] = []) async throws -> String {
        try await send(prompt: prompt, attachments: attachments, slots: FreeStepSlot())
    }
    
    /// A turn no one listens to.
    func send(
        prompt: String,
        attachments: [Attachment],
        slots: any StepSlotProviding
    ) async throws -> String {
        try await send(prompt: prompt, attachments: attachments, slots: slots, onEvent: { _ in })
    }
    
    /// A turn that goes with no file.
    func send(prompt: String, slots: any StepSlotProviding) async throws -> String {
        try await send(prompt: prompt, attachments: [], slots: slots)
    }
    
    /// A compaction outside any pool of step slots.
    func compact() async throws -> Bool {
        try await compact(slots: FreeStepSlot())
    }
    
    private func opened<Value: Sendable>(
        _ settings: AgentSessionSettings,
        lifecycle: AgentSessionLifecycle,
        body: @Sendable () async throws -> Value
    ) async throws -> Value {
        try await withSession(settings, lifecycle: lifecycle, body: body)
    }
}
