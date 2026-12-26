//
//  ListResult.swift
//  MailboxCLI
//
//  Created by JSilver on 12/26/26.
//

import Mailbox

struct ListResult: Codable {
    // MARK: - Property
    let waiting: [String: [Letter]]
    let delivered: [DeliveredLetter]
    
    // MARK: - Initializer
    init(_ ledger: Ledger) {
        self.waiting = ledger.waiting
        self.delivered = ledger.delivered
    }
    
    // MARK: - Public
    // MARK: - Private
}
