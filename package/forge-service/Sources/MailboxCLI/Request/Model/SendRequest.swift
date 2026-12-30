//
//  SendRequest.swift
//  MailboxCLI
//
//  Created by JSilver on 12/26/26.
//

import ForgeService

struct SendRequest: Decodable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case to
        case text
        case name
    }
    
    // MARK: - Property
    let to: String
    let text: String
    /// What the sender calls itself.
    let name: String?
    
    // MARK: - Initializer
    init(to: String, text: String, name: String? = nil) {
        self.to = to
        self.text = text
        self.name = name
    }
    
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(knowing: CodingKeys.self)
        
        self.to = try container.decode(String.self, forKey: .to)
        self.text = try container.decode(String.self, forKey: .text)
        self.name = try container.decodeIfPresent(String.self, forKey: .name)
    }
    
    // MARK: - Public
    // MARK: - Private
}
