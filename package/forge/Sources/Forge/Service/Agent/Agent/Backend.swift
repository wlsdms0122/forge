//
//  Backend.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

protocol Backend: Sendable {
    // Refuses an agent this backend cannot run as it is described.
    func validate(_ agent: Agent) throws
    
    // Refuses a turn that goes with a file of a kind this backend does not take.
    func validate(_ attachments: [Attachment]) throws
    
    /// Whether `session` can continue in place under `agent`, or requires a new
    /// conversation.
    func canContinue(_ session: any BackendSession, with agent: Agent) throws -> Bool
    
    func invoke(_ invocation: AgentInvocation) async throws -> BackendResponse
    func openSession() -> any BackendSession
    
    // What names the session's conversation to this backend, and the session
    // that value names. A backend that keeps the conversation where a later
    // process can reach it writes both.
    func record(of session: any BackendSession) throws -> JSONValue
    func session(from record: JSONValue) throws -> any BackendSession
    
    /// How long the backend's prompt cache outlives a turn; nil where it has none.
    var cacheLifetime: Duration? { get }
}

extension Backend {
    func validate(_ agent: Agent) throws {}
    
    func validate(_ attachments: [Attachment]) throws {
        guard let attachment = attachments.first else { return }
        
        throw BackendAttachmentUnsupported("attachment '\(attachment.path)': this backend takes no attachment")
    }
    
    func canContinue(_ session: any BackendSession, with agent: Agent) throws -> Bool { true }
    
    func openSession() -> any BackendSession { NoSession() }
    
    func record(of session: any BackendSession) throws -> JSONValue {
        throw BackendSessionNotKept("this backend does not keep a session past the invoke that opened it")
    }
    
    func session(from record: JSONValue) throws -> any BackendSession {
        throw BackendSessionNotKept("this backend does not keep a session past the invoke that opened it")
    }
    
    var cacheLifetime: Duration? { nil }
}
