//
//  ToolKind.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation

// A tool as `allowed` names it, whatever pattern it is written with.
enum ToolKind: String, Sendable, Equatable {
    case filesRead = "files.read"
    case filesWrite = "files.write"
    case command
    case web
    case delegate
    case schedule
    case modelContextProtocol = "mcp"
}
