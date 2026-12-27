//
//  LeaveRequest+Decodable.swift
//  InboxCLI
//
//  Created by JSilver on 12/27/26.
//

import Inbox

/// The keys of a question that is asked, of which `group` has to be there.
extension LeaveRequest: Decodable {
    private enum CodingKeys: String, CodingKey {
        case group
    }
    
    public init(from decoder: any Decoder) throws {
        let question = try AskRequest(from: decoder)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        self.init(
            title: question.title,
            body: question.body,
            choices: question.choices,
            group: try container.decode(String.self, forKey: .group),
            subject: question.subject
        )
    }
}
