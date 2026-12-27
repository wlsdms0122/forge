//
//  Request.swift
//  JobCLI
//
//  Created by JSilver on 12/28/26.
//

import ForgeService
import Job

/// A payload: an object of one key, which names what is asked and holds its
/// parameters. A key it does not know is refused.
enum Request: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case create
        case show
        case list
        case update
        case delete
    }
    
    case create(TicketDraft)
    case show(TicketReference)
    case list(TicketFilter)
    case update(TicketChange)
    case delete(TicketReference)
    
    // MARK: - Property
    // MARK: - Initializer
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(knowing: CodingKeys.self)
        
        guard let key = container.allKeys.first, container.allKeys.count == 1 else {
            let known = CodingKeys.allCases.map(\.stringValue).joined(separator: ", ")
            
            throw MalformedPayload("it holds one of: \(known)")
        }
        
        switch key {
        case .create:
            self = .create(try container.decode(TicketDraft.self, forKey: key))
        
        case .show:
            self = .show(try container.decode(TicketReference.self, forKey: key))
        
        case .list:
            self = .list(try container.decode(TicketFilter.self, forKey: key))
        
        case .update:
            self = .update(try container.decode(TicketChange.self, forKey: key))
        
        case .delete:
            self = .delete(try container.decode(TicketReference.self, forKey: key))
        }
    }
    
    // MARK: - Public
    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        switch self {
        case let .create(draft): try container.encode(draft, forKey: .create)
        case let .show(reference): try container.encode(reference, forKey: .show)
        case let .list(filter): try container.encode(filter, forKey: .list)
        case let .update(change): try container.encode(change, forKey: .update)
        case let .delete(reference): try container.encode(reference, forKey: .delete)
        }
    }
    
    // MARK: - Private
}
