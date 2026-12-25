//
//  ToolCall+Value.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation
import Warp

extension ToolCall {
    /// A `Forge.ToolCall` of the `Forge.Turn` a `turn_end` handler is handed.
    var value: Warp.Value {
        get throws {
            let fields: [(name: Name, value: Value)] = [
                (name: "use", value: try use.value),
                (name: "outcome", value: try outcome.value),
                (name: "added_context", value: addedContext.map { context in .string(context) } ?? .null)
            ]
            
            return try Value.holding(fields, named: ForgeVocabulary.toolCallType)
        }
    }
}
