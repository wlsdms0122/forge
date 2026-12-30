//
//  ToolStatus.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation

// How a tool call ended.
enum ToolStatus: String, Sendable, Equatable {
    // The tool did what it was called for.
    case succeeded
    // The tool did not do what it was called for: it failed, or it never ran.
    case failed
    // A `tool_start` handler denied the call, so its tool never ran.
    case denied
}
