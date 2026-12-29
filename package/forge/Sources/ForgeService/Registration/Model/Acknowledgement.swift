//
//  Acknowledgement.swift
//  ForgeService
//
//  Created by JSilver on 12/26/26.
//

import Foundation

/// A reply as the lines `forge service register` takes, one for each call.
struct Acknowledgement {
    // MARK: - Property
    let lines: [Data]
    
    // MARK: - Initializer
    /// The content is spelled once, however many calls it goes to.
    init(_ reply: Reply) throws {
        let wire = Wire()
        let field: String
        let content: Data
        
        switch reply.content {
        case let .result(result):
            field = "result"
            content = try wire.data(from: result)
        
        case let .error(message):
            field = "error"
            content = try wire.data(from: ["message": message])
        }
        
        self.lines = try reply.calls.map { call in
            Data("{\"message_id\":".utf8) + (try wire.data(from: call))
                + Data(",\"\(field)\":".utf8) + content + Data("}".utf8)
        }
    }
    
    // MARK: - Public
    // MARK: - Private
}
