//
//  PermissionConfig.swift
//  Forge
//
//  Created by JSilver on 12/24/26.
//

import Foundation

/// What a permission of one name is on each kind of backend, in that backend's own words.
struct PermissionConfig: Sendable, Equatable {
    // MARK: - Property
    /// The words of the names the binary ships.
    static let shipped: [String: [BackendKind: [String]]] = [
        "read": [
            .claudeCLI: [
                "--tools", "Read,Glob,Grep",
                "--allowedTools", "Read,Glob,Grep",
                "--permission-mode", "dontAsk"
            ],
            .codexCLI: [
                "-c", "sandbox_mode=\"read-only\"",
                "-c", "approval_policy=\"never\"",
                "-c", "web_search=\"disabled\"",
                // A feature turned on for its second version goes before `agents.enabled`.
                "-c", "agents.enabled=false",
                "-c", "features.multi_agent_v2=false"
            ],
            .openAICompatible: []
        ],
        "write": [
            // `acceptEdits` lets the edits in the working directory through, so
            // the tools that edit are shown and not allowed everywhere.
            .claudeCLI: [
                "--tools", "Read,Glob,Grep,Edit,Write,NotebookEdit",
                "--allowedTools", "Read,Glob,Grep",
                "--permission-mode", "acceptEdits"
            ],
            .codexCLI: ["-c", "sandbox_mode=\"workspace-write\"", "-c", "approval_policy=\"never\""],
            .openAICompatible: []
        ],
        "full": [
            .claudeCLI: ["--permission-mode", "bypassPermissions"],
            .codexCLI: ["--dangerously-bypass-approvals-and-sandbox"],
            .openAICompatible: ["*"]
        ]
    ]
    
    let name: String
    /// A kind the name says nothing for has none.
    let words: [BackendKind: [String]]
    /// The commands Forge runs for an agent of the permission, where it is the one that runs them.
    let commandAuthorization: CommandAuthorizationPolicy?
    
    // MARK: - Initializer
    init(name: String, words: [BackendKind: [String]]) throws(ConfigError) {
        for kind in BackendKind.allCases {
            guard let option = Self.ownOption(of: kind, in: words[kind] ?? []) else { continue }
            
            throw ConfigError(
                "config [permission.\(name)]: '\(kind.rawValue)' holds \(option), which Forge writes itself"
            )
        }
        
        do {
            self.commandAuthorization = try words[.openAICompatible].map(CommandAuthorizationPolicy.init(patterns:))
        } catch {
            let reason = (error as? any ForgeError)?.message ?? String(describing: error)
            
            throw ConfigError("config [permission.\(name)]: '\(BackendKind.openAICompatible.rawValue)': \(reason)")
        }
        
        self.name = name
        self.words = words
    }
    
    // MARK: - Public
    // MARK: - Private
    /// The first option among the words that the backend of the kind writes on its own.
    private static func ownOption(of kind: BackendKind, in words: [String]) -> String? {
        switch kind {
        case .claudeCLI:
            return words.first { word in ClaudeBackend.ownOptions.contains(word) }
        
        case .codexCLI:
            return words.lazy.compactMap(CodexBackend.ownOption).first
        
        case .openAICompatible:
            return nil
        }
    }
}
