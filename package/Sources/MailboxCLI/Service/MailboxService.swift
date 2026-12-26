//
//  MailboxService.swift
//  MailboxCLI
//
//  Created by JSilver on 12/26/26.
//

import ForgeService
import Foundation
import Mailbox

/// The broker as a service of forge. A change is in the file before anyone
/// hears of it: an id is given for a letter that is kept.
struct MailboxService: Service {
    // MARK: - Property
    static let name = "mailbox"
    static let schema = ServiceSchema.text
    
    private let file: ReplacedFile<Ledger>
    private let now: () -> Date
    
    private var broker: Broker
    
    // MARK: - Initializer
    /// Writes the file once, so a place that takes none is found before a
    /// letter comes.
    init(file: ReplacedFile<Ledger>, now: @escaping () -> Date = { Date() }) throws {
        self.file = file
        self.now = now
        self.broker = Broker(resuming: try file.read() ?? Ledger())
        
        try file.write(broker.ledger)
    }
    
    // MARK: - Public
    mutating func take(
        _ request: MailboxCLI.Request,
        as call: String,
        from sender: ForgeService.Sender
    ) throws -> [Reply] {
        let ledger = broker.ledger
        let reply: Reply
        
        do throws(Refusal) {
            reply = try settle(request, as: call, from: Caller(sender))
        } catch {
            reply = Reply(to: [call], error: error.description)
        }
        
        try keep(since: ledger)
        
        return [reply]
    }
    
    mutating func cancel(_ call: String) throws -> [Reply] {
        let ledger = broker.ledger
        
        broker.cancel(call)
        try keep(since: ledger)
        
        return []
    }
    
    // MARK: - Private
    private mutating func settle(
        _ request: MailboxCLI.Request,
        as call: String,
        from caller: Caller
    ) throws(Refusal) -> Reply {
        switch request {
        case let .send(parameters):
            let letter = try broker.send(
                parameters.text,
                to: parameters.to,
                from: Author(caller: caller, says: parameters.name),
                at: now()
            )
            
            return Reply(to: [call], result: ["id": letter.id])
        
        case let .take(parameters):
            let letters = broker.take(parameters.name, as: call, from: caller, at: now()) { letter in
                TakenLetter(letter).size
            }
            
            return Reply(to: [call], result: TakeResult(
                letters: letters.map(TakenLetter.init),
                remaining: broker.ledger.waiting[parameters.name, default: []].count
            ))
        
        case .list:
            return Reply(to: [call], result: ListResult(broker.ledger))
        }
    }
    
    private func keep(since ledger: Ledger) throws {
        if broker.ledger != ledger { try file.write(broker.ledger) }
    }
}
