//
//  AskRequest+Decodable.swift
//  InboxCLI
//
//  Created by JSilver on 12/26/26.
//

import ForgeService
import Inbox

extension AskRequest: Decodable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case title
        case body
        case choices
        case group
        case subject
    }
    
    private struct OfferedChoice: Decodable {
        enum CodingKeys: String, CodingKey, CaseIterable {
            case id
            case title
        }
        
        // MARK: - Property
        let choice: Choice
        
        // MARK: - Initializer
        init(from decoder: any Decoder) throws {
            let container = try decoder.container(knowing: CodingKeys.self)
            
            self.choice = Choice(
                id: try container.decode(String.self, forKey: .id),
                title: try container.decode(String.self, forKey: .title)
            )
        }
        
        // MARK: - Public
        // MARK: - Private
    }
    
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(knowing: CodingKeys.self)
        
        self.init(
            title: try container.decode(String.self, forKey: .title),
            body: try container.decodeIfPresent(String.self, forKey: .body),
            choices: try container.decode([OfferedChoice].self, forKey: .choices).map(\.choice),
            group: try container.decodeIfPresent(String.self, forKey: .group),
            subject: try container.decodeIfPresent(String.self, forKey: .subject)
        )
        
        guard !title.isEmpty, !title.contains(where: \.isNewline) else {
            throw MalformedPayload("'title' is one line of text")
        }
        
        guard Set(choices.map(\.id)).count == choices.count else {
            throw MalformedPayload("each of 'choices' has an 'id' of its own")
        }
    }
}
