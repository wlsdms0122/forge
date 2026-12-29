//
//  Request.swift
//  MailboxCLI
//
//  Created by JSilver on 12/26/26.
//

import ForgeService

/// A payload: an object of one key, which names what is asked of the mailbox and
/// holds its parameters. A key it does not know is refused.
enum Request: Decodable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case send
        case take
        case list
    }
    
    private enum NoKeys: CodingKey, CaseIterable {}
    
    case send(SendRequest)
    case take(TakeRequest)
    case list
    
    // MARK: - Property
    // MARK: - Initializer
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(knowing: CodingKeys.self)
        
        guard let key = container.allKeys.first, container.allKeys.count == 1 else {
            let known = CodingKeys.allCases.map(\.stringValue).joined(separator: ", ")
            
            throw MalformedPayload("it holds one of: \(known)")
        }
        
        switch key {
        case .send:
            self = .send(try container.decode(SendRequest.self, forKey: key))
        
        case .take:
            self = .take(try container.decode(TakeRequest.self, forKey: key))
        
        case .list:
            _ = try container.superDecoder(forKey: key).container(knowing: NoKeys.self)
            self = .list
        }
    }
    
    // MARK: - Public
    // MARK: - Private
}
