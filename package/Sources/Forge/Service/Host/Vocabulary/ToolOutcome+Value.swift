//
//  ToolOutcome+Value.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation
import Warp

extension ToolOutcome {
    // The `Forge.ToolOutcome` a `tool_end` handler is handed.
    var value: Warp.Value {
        get throws {
            let fields: [(name: Warp.Name, value: Warp.Value)] = [
                (name: "status", value: try status.value),
                (name: "output", value: .string(output))
            ]

            return try Value.holding(fields, named: ForgeVocabulary.toolOutcomeType)
        }
    }
}
