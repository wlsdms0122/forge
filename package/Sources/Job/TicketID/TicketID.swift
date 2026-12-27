//
//  TicketID.swift
//  Job
//
//  Created by JSilver on 12/28/26.
//

/// The name of a ticket, and of the file it is kept in. Two that differ in
/// nothing but the case of letters are one.
public struct TicketID: Hashable, Codable, Sendable, CustomStringConvertible {
    // MARK: - Property
    public static let form = "1 to 250 characters, each an ASCII letter or digit, '.', '_' or '-', the first not '.'"
    
    public let description: String
    
    // MARK: - Initializer
    /// Nil where the text does not have the form.
    public init?(_ text: String) {
        let isPlain = text.unicodeScalars.allSatisfy { scalar in
            switch scalar {
            case "a"..."z", "A"..."Z", "0"..."9", ".", "_", "-": true
            default: false
            }
        }
        
        guard isPlain, (1...250).contains(text.unicodeScalars.count), !text.hasPrefix(".") else { return nil }
        
        self.description = text
    }
    
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        
        guard let id = TicketID(text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "an id is \(Self.form)")
        }
        
        self = id
    }
    
    /// A new one, eight digits of chance.
    public static func random() -> TicketID {
        let digits = String(UInt32.random(in: .min ... .max), radix: 16)
        
        return TicketID(verbatim: "j-" + String(repeating: "0", count: 8 - digits.count) + digits)
    }
    
    private init(verbatim text: String) {
        self.description = text
    }
    
    // MARK: - Public
    public static func == (left: TicketID, right: TicketID) -> Bool {
        left.description.lowercased() == right.description.lowercased()
    }
    
    public func hash(into hasher: inout Hasher) {
        hasher.combine(description.lowercased())
    }
    
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        
        try container.encode(description)
    }
    
    // MARK: - Private
}
