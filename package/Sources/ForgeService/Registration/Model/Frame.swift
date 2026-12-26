//
//  Frame.swift
//  ForgeService
//
//  Created by JSilver on 12/25/26.
//

/// A line of `forge service register`.
enum Frame<Request: Decodable>: Decodable {
    private enum CodingKeys: String, CodingKey {
        case kind
        case messageID = "message_id"
        case envelope
        case payload
    }
    
    /// A message whose content does not read still has a caller to be told so.
    case message(id: String, content: Result<Message<Request>, any Error>)
    case cancellation(id: String)
    /// A kind this program does not know, which is to be passed over.
    case unknown
    
    // MARK: - Property
    // MARK: - Initializer
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        switch try container.decode(String.self, forKey: .kind) {
        case "service.message":
            self = .message(
                id: try container.decode(String.self, forKey: .messageID),
                content: Result {
                    Message(
                        sender: try container.decode(Sender.self, forKey: .envelope),
                        request: try container.decode(Request.self, forKey: .payload)
                    )
                }
            )
        
        case "service.message_cancelled":
            self = .cancellation(id: try container.decode(String.self, forKey: .messageID))
        
        default:
            self = .unknown
        }
    }
    
    // MARK: - Public
    // MARK: - Private
}
