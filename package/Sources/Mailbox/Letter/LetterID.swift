//
//  LetterID.swift
//  Mailbox
//
//  Created by JSilver on 12/26/26.
//

/// The place of a letter among all the mailbox was ever sent, whoever they are
/// for, written as `l-12`.
public struct LetterID: Codable, Comparable, CustomStringConvertible, Hashable, Sendable {
    // MARK: - Property
    private static let prefix = "l-"
    
    let number: Int
    
    public var description: String { "\(Self.prefix)\(number)" }
    
    // MARK: - Initializer
    init(number: Int) {
        self.number = number
    }
    
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        
        guard text.hasPrefix(Self.prefix), let number = Int(text.dropFirst(Self.prefix.count)) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "'\(text)' is not the id of a letter"
            )
        }
        
        self.number = number
    }
    
    // MARK: - Public
    public static func < (lhs: LetterID, rhs: LetterID) -> Bool {
        lhs.number < rhs.number
    }
    
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        
        try container.encode(description)
    }
    
    // MARK: - Private
}
