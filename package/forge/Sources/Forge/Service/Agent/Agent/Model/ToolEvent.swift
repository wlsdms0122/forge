//
//  ToolEvent.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct ToolEvent: Sendable, Equatable {
    // MARK: - Property
    var id: String?
    var name: String?
    var input: String?
    var result: String
    var isError: Bool
    var startedAt: Date?
    var completedAt: Date?
    /// The command line, where the call runs one.
    var command: String?
    /// A `tool_start` handler denied the call.
    var isDenied = false
    /// A subagent made the call, not the agent of the turn.
    var isSubagents = false
    /// What a `tool_end` handler returned at the call's end and the agent was handed.
    var addedContext: String?
    
    var durationMs: Int? {
        guard let startedAt, let completedAt else { return nil }
        
        return Int((completedAt.timeIntervalSince(startedAt) * 1000).rounded())
    }
    
    // MARK: - Initializer
    init(
        id: String? = nil,
        name: String? = nil,
        input: String? = nil,
        result: String = "",
        isError: Bool = false,
        startedAt: Date? = nil,
        completedAt: Date? = nil,
        command: String? = nil
    ) {
        self.id = id
        self.name = name
        self.input = input
        self.result = result
        self.isError = isError
        self.startedAt = startedAt
        self.completedAt = completedAt
        self.command = command
    }
    
    // MARK: - Public
    /// The call as the record of a turn that is over holds it: one that was
    /// never told as ended did not do what it was called for.
    func settled() -> ToolEvent {
        guard completedAt == nil else { return self }
        
        var event = self
        event.isError = true
        event.result = ToolOutcome.unended
        
        return event
    }
    
    // MARK: - Private
}
