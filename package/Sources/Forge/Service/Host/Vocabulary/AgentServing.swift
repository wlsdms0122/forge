//
//  AgentServing.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation
import Warp

/// The agent session is ambient: `invoke` opens it, `agent` steps inside speak
/// through it, and `parallel` children do not inherit it. The provider owns that
/// scoping; actions only open sessions and send prompts.
protocol AgentServing: Sendable {
    /// A handler of `lifecycle` runs inside the session when its event happens:
    /// the session's before a turn, once for each time the event happened, and
    /// a turn's around every turn the body sends.
    func withSession(
        _ settings: AgentSessionSettings,
        lifecycle: AgentSessionLifecycle,
        body: @Sendable () async throws -> Warp.Value
    ) async throws -> Warp.Value
    
    /// One turn of the current session. An attachment its backend does not take
    /// refuses it before anything of the turn runs. Each agent process the turn
    /// runs holds a step slot of `slots`; a handler the turn calls for runs
    /// holding none, since its own steps take theirs. `onEvent` is handed what
    /// happens in the turn as it happens, and none of it after this returns.
    func send(
        prompt: String,
        attachments: [Attachment],
        slots: any StepSlotProviding,
        onEvent: @escaping @Sendable (AgentTurnEvent) async -> Void
    ) async throws -> String
    
    /// Compacts the current session's conversation, holding a step slot of
    /// `slots`, and answers whether there was a conversation to compact.
    func compact(slots: any StepSlotProviding) async throws -> Bool
}
