//
//  BackendFactory.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

enum BackendFactory {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Public
    static func make(
        _ configuration: BackendConfiguration,
        permissions: [Permission],
        hooks: BackendHookRelay
    ) -> any Backend {
        switch configuration {
        case let .claude(executable):
            return ClaudeBackend(
                executable: executable,
                translator: ClaudeTranslator(
                    permissions: table(of: permissions, for: .claude) { permission in permission.words[.claude] }
                ),
                hooks: hooks
            )
        
        case let .codex(executable):
            return CodexBackend(
                executable: executable,
                translator: CodexTranslator(
                    permissions: table(of: permissions, for: .codex) { permission in permission.words[.codex] }
                ),
                hooks: hooks
            )
        
        case let .antigravity(executable):
            return AntigravityBackend(
                executable: executable,
                translator: AntigravityTranslator(
                    permissions: table(of: permissions, for: .antigravity) { permission in
                        permission.words[.antigravity]
                    }
                ),
                hooks: hooks
            )
        
        case let .openAICompatible(endpoint, apiKey):
            return AgentLoopBackend(
                transport: OpenAICompatibleTransport(baseURL: endpoint, apiKey: apiKey),
                translator: OpenAICompatibleTranslator(
                    permissions: table(of: permissions, for: .openAICompatible, meaning: \.commandAuthorization)
                )
            )
        }
    }
    
    // MARK: - Private
    /// The permissions that say something for the kind, each as what it says.
    private static func table<Meaning: Sendable>(
        of permissions: [Permission],
        for kind: BackendKind,
        meaning: (Permission) -> Meaning?
    ) -> PermissionTable<Meaning> {
        var meanings: [String: Meaning] = [:]
        
        for permission in permissions { meanings[permission.name] = meaning(permission) }
        
        return PermissionTable(meanings, for: kind)
    }
}
