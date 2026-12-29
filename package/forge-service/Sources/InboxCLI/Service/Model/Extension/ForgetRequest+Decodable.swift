//
//  ForgetRequest+Decodable.swift
//  InboxCLI
//
//  Created by JSilver on 12/26/26.
//

import ForgeService
import Inbox

extension ForgetRequest: Decodable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case group
        case subject
    }
    
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(knowing: CodingKeys.self)
        
        self.init(
            group: try container.decode(String.self, forKey: .group),
            subject: try container.decodeIfPresent(String.self, forKey: .subject)
        )
    }
}
