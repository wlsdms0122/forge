//
//  ToolCall.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation

// One tool call of a turn that is over: the call and how it ended.
struct ToolCall: Sendable, Equatable {
    // MARK: - Property
    let use: ToolUse
    let outcome: ToolOutcome

    // MARK: - Initializer
    init(use: ToolUse, outcome: ToolOutcome) {
        self.use = use
        self.outcome = outcome
    }

    // What a turn's record holds of one of its calls, its output cut short. A
    // record without the backend's name for the call has none to tell it by.
    init(_ event: ToolEvent) {
        let outcome = ToolOutcome(event)
        let input = event.input.flatMap { input in
            try? JSONDecoder().decode(JSONValue.self, from: Data(input.utf8))
        }

        self.init(
            use: ToolUse(
                id: event.id ?? "",
                kind: event.kind,
                name: event.name ?? "",
                input: input ?? event.input.map { input in .string(input) } ?? .null,
                command: event.command
            ),
            outcome: ToolOutcome(status: outcome.status, output: String(outcome.output.prefix(300)))
        )
    }

    // MARK: - Public
    // MARK: - Private
}
