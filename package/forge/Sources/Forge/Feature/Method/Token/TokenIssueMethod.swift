//
//  TokenIssueMethod.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

struct TokenIssueMethod: Sendable {
    // MARK: - Property
    let authority: TokenAuthority
    
    // MARK: - Initializer
    init(authority: TokenAuthority) {
        self.authority = authority
    }
    
    // MARK: - Public
    static func isIssuable(_ principal: String) -> Bool {
        principal == "system:runner"
            || principal == "system:admin"
            || principal.hasPrefix("admin:")
    }
    
    static func isWellFormed(_ principal: String) -> Bool {
        principal == "system:runner" || Principal.isAdministrator(principal)
    }
    
    static func canIssue(presenter: String, requested: String) -> Bool {
        Principal.isAdministrator(presenter)
    }
    
    func handle(_ request: RPCRequest, claims: TokenClaims) async throws -> JSONValue {
        let principal = try request.fields.requiredText("principal")
        
        guard Self.isIssuable(principal) else {
            throw ProtocolError(
                "token.issue: principal '\(principal)' is not in the issuable set"
                    + " — see `forge token issue --help`"
            )
        }
        
        guard Self.isWellFormed(principal) else {
            throw ProtocolError(
                "token.issue: principal '\(principal)' is malformed"
                    + " — admin:<user> needs a non-empty [A-Za-z0-9_.-] user"
            )
        }
        
        guard Self.canIssue(presenter: claims.principal, requested: principal) else {
            throw ProtocolError(
                "token.issue: principal '\(claims.principal)' may not issue '\(principal)'"
                    + " — only admin-tier tokens can delegate"
            )
        }
        
        let issued = TokenClaims(principal: principal)
        let token = authority.mint(issued)
        
        return ["token": .string(token), "id": .string(issued.id), "principal": .string(principal)]
    }
    
    // MARK: - Private
}
