//
//  Broker+Testing.swift
//  MailboxTests
//
//  Created by JSilver on 12/26/26.
//

import Foundation
@testable import Mailbox

extension Broker {
    /// Sends one letter for each text, and gives their ids.
    @discardableResult
    mutating func send(_ texts: [String], to name: String) throws -> [String] {
        try texts.map { text in
            try send(
                text,
                to: name,
                from: Author(caller: .run("r-1", root: "r-0"), says: nil),
                at: Date(timeIntervalSince1970: 1)
            )
            .id
            .description
        }
    }
    
    /// Has a letter count as long as its text.
    mutating func take(_ name: String, as call: String) -> [String] {
        take(name, as: call, from: .run("r-9", root: "r-8"), at: Date(timeIntervalSince1970: 2)) { letter in
            letter.text.utf16.count
        }
        .map(\.text)
    }
}
