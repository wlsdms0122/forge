//
//  TicketID+Codable.swift
//  Job
//
//  Created by JSilver on 12/28/26.
//

extension TicketID: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        
        guard let id = TicketID(text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "an id is \(Self.form)")
        }
        
        self = id
    }
    
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        
        try container.encode(description)
    }
}
