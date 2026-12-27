//
//  ToolOutcome.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation

// The end of a tool call.
struct ToolOutcome: Sendable, Equatable {
    // MARK: - Property
    let status: ToolStatus
    // What the tool returned, or why it did not.
    let output: String

    // Why a call failed that was still going as its agent ended.
    static let unended = "the turn ended before the tool did"

    // MARK: - Initializer
    init(status: ToolStatus = .succeeded, output: String) {
        self.status = status
        self.output = output
    }

    // What a turn's record holds of the end of one of its calls.
    init(_ event: ToolEvent) {
        let status: ToolStatus = event.isDenied ? .denied : event.isError ? .failed : .succeeded

        self.init(status: status, output: event.result)
    }

    // MARK: - Public
    // MARK: - Private
}
