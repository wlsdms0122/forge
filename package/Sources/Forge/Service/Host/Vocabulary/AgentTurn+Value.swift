//
//  AgentTurn+Value.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation
import Warp

extension AgentTurn {
    // The `Forge.Turn` a `turn_end` handler is handed.
    var value: Warp.Value {
        get throws {
            try Value.holding(
                [
                    (name: "prompt", value: .string(prompt)),
                    (name: "failed", value: .bool(isFailed)),
                    (name: "text", value: .string(text)),
                    (name: "tools", value: .array(try tools.map { call in try call.value }))
                ],
                named: ForgeVocabulary.turnType
            )
        }
    }
}
