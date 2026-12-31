//
//  AntigravityAgent.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// The agents of agy's that the shipped permissions name. What keeps an agent
/// from a tool no permission rule of agy's has a word for, a search of the web
/// among them, is that its definition does not list it.
enum AntigravityAgent: String, CaseIterable, Sendable {
    case read = "forge-read"
    case write = "forge-write"
    
    // MARK: - Property
    /// The definition as agy reads it from a file. It says nothing to the model.
    var definition: String {
        """
        ---
        name: \(rawValue)
        description: \(description)
        tools: [\(tools.joined(separator: ", "))]
        mainAgent: true
        subagent: false
        ---
        
        """
    }
    
    private var description: String {
        switch self {
        case .read: "Reads and searches files."
        case .write: "Reads, searches and edits files."
        }
    }
    
    private var tools: [String] {
        let reading = ["read_file", "list_dir", "find_by_name", "grep_search"]
        
        return switch self {
        case .read: reading
        case .write: reading + ["write_file", "edit_file"]
        }
    }
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
