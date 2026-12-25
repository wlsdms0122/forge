//
//  AgentTurn+Value.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation
import Warp

extension AgentTurn {
    /// The `Forge.Turn` the `turn_end` handler of this invoke is handed.
    func value(for invoke: UUID) throws -> Warp.Value {
        try Value.holding(
            [
                (name: "prompt", value: .string(prompt)),
                (name: "failed", value: .bool(isFailed)),
                (name: "text", value: .string(text)),
                (name: "tools", value: .array(try tools.map { call in try call.value })),
                (
                    name: "unread",
                    value: .array(
                        unread
                            .filter { context in context.invoke == invoke }
                            .map { context in .string(context.text) }
                    )
                )
            ],
            named: ForgeVocabulary.turnType
        )
    }
}
