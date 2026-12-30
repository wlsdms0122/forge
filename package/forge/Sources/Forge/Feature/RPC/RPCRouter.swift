//
//  RPCRouter.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

struct RPCRouter: Sendable {
    typealias StreamingHandler = @Sendable (RPCRequest, any EventSink) async throws -> Void
    
    // MARK: - Property
    let methods: [String: RPCMethod]
    let authority: TokenAuthority
    
    // MARK: - Initializer
    init(methods: [RPCMethod], authority: TokenAuthority) {
        self.methods = Dictionary(uniqueKeysWithValues: methods.map { method in (method.name, method) })
        self.authority = authority
    }
    
    // MARK: - Public
    /// `isOwner` is whether the request came from the user this daemon runs as.
    func dispatch(_ request: RPCRequest, isOwner: Bool) async throws -> JSONValue {
        switch methods[request.method]?.handler {
        case let .open(handle):
            return try await handle(request)
        
        case let .unary(access, handle):
            return try await handle(request, try claims(of: request, access: access, isOwner: isOwner))
        
        case .streaming, nil:
            throw UnknownMethod("unknown method: \(request.method)")
        }
    }
    
    func streamingHandler(for method: String, isOwner: Bool) -> StreamingHandler? {
        guard case let .streaming(access, handle) = methods[method]?.handler else { return nil }
        
        return { request, sink in
            try await handle(request, try claims(of: request, access: access, isOwner: isOwner), sink)
        }
    }
    
    // MARK: - Private
    /// Who asks. A token says it, and a request without one is the owner's own.
    /// An empty token is not one left out: whoever sent it meant to hand one.
    private func claims(of request: RPCRequest, access: RPCMethod.Access, isOwner: Bool) throws -> TokenClaims {
        guard let field = request.fields["token"] else {
            guard isOwner else {
                throw ProtocolError(
                    "'token' required: only the user this daemon runs as asks without one"
                        + " (they issue one with `forge token issue`)"
                )
            }
            
            return TokenClaims(principal: Principal.administrator)
        }
        
        guard let token = field.stringValue, !token.isEmpty else {
            throw ProtocolError("'token' must be a string that is not empty")
        }
        
        guard let claims = authority.verify(token) else {
            throw TokenRejected(
                "token verification failed — signature does not match this daemon's seed"
                    + " (reissue required)"
            )
        }
        
        if case .operator = access, Principal.workflow(of: claims.principal) != nil {
            throw ProtocolError(
                "\(request.method): a workflow subprocess token cannot perform this operator action"
                    + " — use an operator/service token"
            )
        }
        
        return claims
    }
}
