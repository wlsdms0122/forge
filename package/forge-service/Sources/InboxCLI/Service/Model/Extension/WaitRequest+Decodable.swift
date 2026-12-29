//
//  WaitRequest+Decodable.swift
//  InboxCLI
//
//  Created by JSilver on 12/26/26.
//

import ForgeService
import Inbox

extension WaitRequest: Decodable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case revision
    }
    
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(knowing: CodingKeys.self)
        
        self.init(revision: try container.decode(Int.self, forKey: .revision))
    }
}
