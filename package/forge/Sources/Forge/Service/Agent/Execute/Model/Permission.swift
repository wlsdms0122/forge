//
//  Permission.swift
//  Forge
//
//  Created by JSilver on 12/24/26.
//

import Foundation

/// What a permission of one name is on each kind of backend, in that backend's own words.
struct Permission: Sendable, Equatable {
    // MARK: - Property
    /// The words of the names the binary ships.
    static let shipped: [String: [BackendKind: [String]]] = [
        "read": [
            .claude: [
                "--tools", "Read,Glob,Grep",
                "--allowedTools", "Read,Glob,Grep",
                "--permission-mode", "dontAsk"
            ],
            .codex: [
                "-c", "sandbox_mode=\"read-only\"",
                "-c", "approval_policy=\"never\"",
                "-c", "web_search=\"disabled\"",
                // A feature turned on for its second version goes before `agents.enabled`.
                "-c", "agents.enabled=false",
                "-c", "features.multi_agent_v2=false"
            ],
            // A tool nobody can be asked for ends the turn without an answer,
            // and one that a rule denies lets it go on.
            .antigravity: [
                "--agent", AntigravityAgent.read.rawValue,
                "--settings", #"{"agentMode":"","toolPermission":"request-review","permissions":{"allow":["read_file(*)"],"#
                    + #""deny":["write_file(*)","command(*)","read_url(*)","execute_url(*)","download_url(*)","mcp(*)"]}}"#
            ],
            .openAICompatible: []
        ],
        "write": [
            // `acceptEdits` lets the edits in the working directory through, so
            // the tools that edit are shown and not allowed everywhere.
            .claude: [
                "--tools", "Read,Glob,Grep,Edit,Write,NotebookEdit",
                "--allowedTools", "Read,Glob,Grep",
                "--permission-mode", "acceptEdits"
            ],
            .codex: ["-c", "sandbox_mode=\"workspace-write\"", "-c", "approval_policy=\"never\""],
            .antigravity: [
                "--agent", AntigravityAgent.write.rawValue,
                "--mode", "accept-edits",
                "--settings", #"{"toolPermission":"request-review","permissions":{"allow":["read_file(*)"],"#
                    + #""deny":["command(*)","read_url(*)","execute_url(*)","download_url(*)","mcp(*)"]}}"#
            ],
            .openAICompatible: []
        ],
        "full": [
            .claude: ["--permission-mode", "bypassPermissions"],
            .codex: ["--dangerously-bypass-approvals-and-sandbox"],
            .antigravity: ["--dangerously-skip-permissions"],
            .openAICompatible: ["*"]
        ]
    ]
    
    let name: String
    /// A kind the name says nothing for has none.
    let words: [BackendKind: [String]]
    /// The commands Forge runs for an agent of the permission, where it is the one that runs them.
    let commandAuthorization: CommandAuthorizationPolicy?
    
    // MARK: - Initializer
    init(name: String, words: [BackendKind: [String]]) throws(PermissionDeclarationError) {
        for kind in BackendKind.allCases {
            guard let option = Self.ownOption(of: kind, in: words[kind] ?? []) else { continue }
            
            throw PermissionDeclarationError("'\(kind.rawValue)' holds \(option), which Forge writes itself")
        }
        
        do {
            self.commandAuthorization = try words[.openAICompatible].map(CommandAuthorizationPolicy.init(patterns:))
        } catch {
            let reason = (error as? any ForgeError)?.message ?? String(describing: error)
            
            throw PermissionDeclarationError("'\(BackendKind.openAICompatible.rawValue)': \(reason)")
        }
        
        self.name = name
        self.words = words
    }
    
    // MARK: - Public
    // MARK: - Private
    /// The first option among the words that the backend of the kind writes on its own.
    private static func ownOption(of kind: BackendKind, in words: [String]) -> String? {
        switch kind {
        case .claude:
            return words.first { word in ClaudeBackend.ownOptions.contains(word) }
        
        case .codex:
            return words.lazy.compactMap(CodexBackend.ownOption).first
        
        case .antigravity:
            return words.first { word in AntigravityBackend.ownOptions.contains(word) }
        
        case .openAICompatible:
            return nil
        }
    }
}
