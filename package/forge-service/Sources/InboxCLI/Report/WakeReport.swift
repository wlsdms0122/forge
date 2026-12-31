//
//  WakeReport.swift
//  InboxCLI
//
//  Created by JSilver on 12/31/26.
//

import TerminalText

/// What whoever gave an answer is told where it did not wake the one who asked.
struct WakeReport {
    // MARK: - Property
    private let result: WakeResult
    private let group: String
    
    /// Nothing where there is nothing to do.
    var text: String? {
        guard let left = result.left.first(where: { entry in entry.group == group }) else { return nil }
        
        return """
            The answer is kept, but \(TerminalText(group)) is not woken yet: \(TerminalText(left.reason))
            To try again: forge workflow dispatch \(WakeResult.workflow)
            """
    }
    
    // MARK: - Initializer
    init(_ result: WakeResult, group: String) {
        self.result = result
        self.group = group
    }
    
    // MARK: - Public
    // MARK: - Private
}
