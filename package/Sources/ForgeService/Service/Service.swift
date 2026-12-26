//
//  Service.swift
//  ForgeService
//
//  Created by JSilver on 12/26/26.
//

/// What a service does with each payload it is sent. A call is named by the
/// caller's message, and is answered by the one reply that names it, at once or
/// from a later call. `ServiceHost` runs it.
public protocol Service {
    /// A payload. One that does not decode is answered with an error that says
    /// what is wrong, and the service does not hear of it.
    associatedtype Request: Decodable
    
    /// What it is registered as with forge.
    static var name: String { get }
    /// The payloads it takes, as `forge service describe` shows them: a JSON object.
    static var schema: String { get }
    
    /// Throws where a change could not be kept, and the host stops: nothing is answered.
    mutating func take(_ request: Request, as call: String, from sender: Sender) throws -> [Reply]
    /// The caller stopped waiting before an answer reached it. Throws as `take` does.
    mutating func cancel(_ call: String) throws -> [Reply]
}
