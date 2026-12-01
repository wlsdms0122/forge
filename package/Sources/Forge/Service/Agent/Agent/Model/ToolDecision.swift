//
//  ToolDecision.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation

// What a `tool_start` handler decided about a tool call.
enum ToolDecision: Sendable, Equatable {
    case allow
    case deny(reason: String)
}
