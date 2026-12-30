//
//  Request+Decodable.swift
//  InboxCLI
//
//  Created by JSilver on 12/26/26.
//

import ForgeService
import Inbox

/// A payload: an object of one key, which names what is asked of the inbox and
/// holds its parameters. A key it does not know is refused.
extension Request: Decodable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case ask
        case leave
        case take
        case withdraw
        case list
        case wait
        case answer
        case forget
    }
    
    private enum NoKeys: CodingKey, CaseIterable {}
    
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(knowing: CodingKeys.self)
        
        guard let key = container.allKeys.first, container.allKeys.count == 1 else {
            let known = CodingKeys.allCases.map(\.stringValue).joined(separator: ", ")
            
            throw MalformedPayload("it holds one of: \(known)")
        }
        
        switch key {
        case .ask:
            self = .ask(try container.decode(AskRequest.self, forKey: key))
        
        case .leave:
            self = .leave(try container.decode(LeaveRequest.self, forKey: key))
        
        case .take:
            self = .take(try container.decode(TakeRequest.self, forKey: key))
        
        case .withdraw:
            self = .withdraw(try container.decode(WithdrawRequest.self, forKey: key))
        
        case .list:
            _ = try container.superDecoder(forKey: key).container(knowing: NoKeys.self)
            self = .list
        
        case .wait:
            self = .wait(try container.decode(WaitRequest.self, forKey: key))
        
        case .answer:
            self = .answer(try container.decode(AnswerRequest.self, forKey: key))
        
        case .forget:
            self = .forget(try container.decode(ForgetRequest.self, forKey: key))
        }
    }
}
