//
//  Author.swift
//  Mailbox
//
//  Created by JSilver on 12/26/26.
//

/// Written as the caller's own fields with the name it goes by beside them.
public struct Author: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case says
    }
    
    // MARK: - Property
    public let caller: Caller
    /// The name the author gave itself, which nothing vouches for.
    public let says: String?
    
    // MARK: - Initializer
    public init(caller: Caller, says: String?) {
        self.caller = caller
        self.says = says
    }
    
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        self.caller = try Caller(from: decoder)
        self.says = try container.decodeIfPresent(String.self, forKey: .says)
    }
    
    // MARK: - Public
    public func encode(to encoder: any Encoder) throws {
        try caller.encode(to: encoder)
        
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(says, forKey: .says)
    }
    
    // MARK: - Private
}
