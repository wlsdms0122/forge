//
//  InboxService.swift
//  InboxCLI
//
//  Created by JSilver on 12/26/26.
//

import ForgeService
import Foundation
import Inbox

/// The broker as a service of forge. A change is in the file before anyone
/// hears of it: a question that is not kept is not held.
struct InboxService: Service {
    // MARK: - Property
    static let name = "inbox"
    static let schema = ServiceSchema.text
    
    private let file: ReplacedFile<Ledger>
    private let now: () -> Date
    
    private var broker: Broker
    
    // MARK: - Initializer
    /// Writes the file once, so a place that takes none is found before a
    /// question comes.
    init(file: ReplacedFile<Ledger>, now: @escaping () -> Date = { Date() }) throws {
        self.file = file
        self.now = now
        self.broker = Broker(resuming: try file.read() ?? Ledger(), at: now()) { entry in
            TakenAnswer(entry).size
        }
        
        try file.write(broker.ledger)
    }
    
    // MARK: - Public
    mutating func take(
        _ request: Inbox.Request,
        as call: String,
        from sender: ForgeService.Sender
    ) throws -> [ForgeService.Reply] {
        let revision = broker.ledger.revision
        let replies = broker.take(request, as: call, from: Inbox.Sender(sender), at: now())
        
        try keep(since: revision)
        
        return replies.map { reply in ForgeService.Reply(reply) }
    }
    
    mutating func cancel(_ call: String) throws -> [ForgeService.Reply] {
        let revision = broker.ledger.revision
        let replies = broker.cancel(call, at: now())
        
        try keep(since: revision)
        
        return replies.map { reply in ForgeService.Reply(reply) }
    }
    
    // MARK: - Private
    private func keep(since revision: Int) throws {
        if broker.ledger.revision != revision { try file.write(broker.ledger) }
    }
}
