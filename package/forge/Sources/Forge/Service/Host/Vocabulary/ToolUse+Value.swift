//
//  ToolUse+Value.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation
import Warp

extension ToolUse {
    /// The `Forge.ToolUse` a tool handler is handed.
    var value: Warp.Value {
        get throws {
            let input: Value = try ValueBridge.value(input)
            let fields: [(name: Name, value: Value)] = [
                (name: "id", value: .string(id)),
                (name: "name", value: .string(name)),
                (name: "input", value: input),
                (name: "command", value: command.map { command in .string(command) } ?? .null),
                (name: "subagent", value: .bool(isSubagents))
            ]
            
            return try Value.holding(fields, named: ForgeVocabulary.toolUseType)
        }
    }
}
