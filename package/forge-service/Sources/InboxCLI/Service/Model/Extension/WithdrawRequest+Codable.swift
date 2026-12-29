//
//  WithdrawRequest+Codable.swift
//  InboxCLI
//
//  Created by JSilver on 12/27/26.
//

import ForgeService
import Inbox

extension WithdrawRequest: Codable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case id
    }
    
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(knowing: CodingKeys.self)
        
        self.init(id: try container.decode(String.self, forKey: .id))
    }
    
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        try container.encode(id, forKey: .id)
    }
}
