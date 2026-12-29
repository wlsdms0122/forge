//
//  TranscriptBackend.swift
//  ForgeTests
//
//  Created by JSilver on 11/22/26.
//

@testable import Forge
import Foundation

/// A backend that keeps each conversation's prompts under the session's id, the
/// way a backend with resumable sessions does. A turn replies with the prompts
/// the conversation has seen so far, joined by a comma, and reports a
/// conversation of `tokensPerPrompt` a prompt. Its own compaction leaves one
/// entry, "…", in place of a conversation's prompts.
final class TranscriptBackend: CompactingBackend, @unchecked Sendable {
    final class Session: BackendSession, @unchecked Sendable {
        // MARK: - Property
        let id: String
        /// Whether a turn has gone into the conversation, so the next resumes it.
        var isEstablished: Bool
        
        // MARK: - Initializer
        init(id: String, isEstablished: Bool = false) {
            self.id = id
            self.isEstablished = isEstablished
        }
        
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    let invocations = OrderedCollector<AgentInvocation>()
    // The ids of the sessions compacted, in order.
    let compactions = OrderedCollector<String>()
    // The node each turn and each compaction ran on, in order.
    let nodes = OrderedCollector<String?>()
    let cacheLifetime: Duration?
    // The prompt whose turn the backend compacts its conversation during.
    let overflowingPrompt: String?
    // The prompt whose turn exits nonzero once the conversation has taken it.
    let failingPrompt: String?
    // Whether a compaction this backend is asked for cuts the conversation.
    let compacts: Bool
    let tokensPerPrompt: Int
    
    private let lock = NSLock()
    private var transcripts: [String: [String]] = [:]
    
    // MARK: - Initializer
    init(
        cacheLifetime: Duration? = .seconds(3600),
        overflowingPrompt: String? = nil,
        failingPrompt: String? = nil,
        compacts: Bool = true,
        tokensPerPrompt: Int = 1000
    ) {
        self.cacheLifetime = cacheLifetime
        self.overflowingPrompt = overflowingPrompt
        self.failingPrompt = failingPrompt
        self.compacts = compacts
        self.tokensPerPrompt = tokensPerPrompt
    }
    
    // MARK: - Public
    func validate(_ attachments: [Attachment]) throws { try BackendKind.claudeCLI.validate(attachments) }
    
    func invoke(_ invocation: AgentInvocation) async throws -> BackendResponse {
        guard let session = invocation.session as? Session else {
            throw BackendProtocolViolation("a turn came without a transcript session")
        }
        
        invocations.append(invocation)
        nodes.append(LogContext.nodeID)
        
        let prompts = try lock.withLock {
            // An established session names a conversation the backend must still have.
            guard !session.isEstablished || transcripts[session.id] != nil else {
                throw BackendSessionLost(
                    "no conversation for \(session.id)",
                    exit: BackendNonzeroExit("transcript exit 1", exitCode: 1)
                )
            }
            
            // A conversation opens under an id once.
            guard session.isEstablished || transcripts[session.id] == nil else {
                throw BackendNonzeroExit("session \(session.id) is already in use", exitCode: 1)
            }
            
            session.isEstablished = true
            transcripts[session.id, default: []].append(invocation.prompt)
            
            return transcripts[session.id] ?? []
        }
        
        if invocation.prompt == failingPrompt {
            throw BackendNonzeroExit("transcript exit 1", exitCode: 1)
        }
        
        return BackendResponse(
            text: prompts.joined(separator: ","),
            durationMs: 1,
            contextTokens: prompts.count * tokensPerPrompt,
            isCompacted: invocation.prompt == overflowingPrompt
        )
    }
    
    func openSession() -> any BackendSession {
        Session(id: UUID().uuidString)
    }
    
    func record(of session: any BackendSession) throws -> JSONValue {
        guard let session = session as? Session else {
            throw BackendSessionNotKept("the session is not a transcript session")
        }
        
        return ["id": .string(session.id), "established": .bool(session.isEstablished)]
    }
    
    func session(from record: JSONValue) throws -> any BackendSession {
        guard let id = record["id"]?.stringValue, let isEstablished = record["established"]?.boolValue else {
            throw BackendSessionNotKept("the record does not name a transcript session")
        }
        
        return Session(id: id, isEstablished: isEstablished)
    }
    
    func compact(
        _ session: any BackendSession,
        turn: @Sendable (String) async throws -> BackendResponse
    ) async throws -> BackendResponse {
        guard let session = session as? Session else {
            throw BackendProtocolViolation("a compaction came without a transcript session")
        }
        
        try lock.withLock {
            guard transcripts[session.id] != nil else {
                throw BackendSessionLost(
                    "no conversation for \(session.id)",
                    exit: BackendNonzeroExit("transcript exit 1", exitCode: 1)
                )
            }
            
            if compacts { transcripts[session.id] = ["…"] }
        }
        
        compactions.append(session.id)
        nodes.append(LogContext.nodeID)
        
        return BackendResponse(text: "", durationMs: 1, isCompacted: compacts)
    }
    
    /// Drops every conversation, as a backend whose own storage was cleared.
    func forgetAll() {
        lock.withLock { transcripts = [:] }
    }
    
    // MARK: - Private
}
