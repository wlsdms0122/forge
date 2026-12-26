//
//  AnswerRequest+Codable.swift
//  InboxCLI
//
//  Created by JSilver on 12/26/26.
//

import ForgeService
import Inbox

extension AnswerRequest: Codable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case id
        case choice
        case text
        case remember
    }
    
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(knowing: CodingKeys.self)
        
        self.init(
            id: try container.decode(String.self, forKey: .id),
            answer: Answer(
                choice: try container.decodeIfPresent(String.self, forKey: .choice),
                text: try container.decodeIfPresent(String.self, forKey: .text)
            ),
            remember: try container.decodeIfPresent(Bool.self, forKey: .remember) ?? false
        )
    }
    
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(answer.choice, forKey: .choice)
        try container.encodeIfPresent(answer.text, forKey: .text)
        try container.encode(remember, forKey: .remember)
    }
}
