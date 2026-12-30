//
//  Broker.swift
//  Mailbox
//
//  Created by JSilver on 12/26/26.
//

import Foundation
import Handover

/// Stands between those who send and those who take. What a name is, and
/// whether anyone takes under it, is not known here.
public struct Broker {
    // MARK: - Property
    /// An agent on claude reads 10,000 of the same units at once, the least of
    /// the backends: a letter at the limit fits with what is written around it.
    private static let textLimit = 8_000
    private static let nameLimit = 1_000
    
    public private(set) var ledger: Ledger
    
    private var handouts = HandoutHistory<Letter>()
    
    // MARK: - Initializer
    public init(resuming ledger: Ledger) {
        self.ledger = ledger
    }
    
    // MARK: - Public
    public mutating func send(
        _ text: String,
        to name: String,
        from author: Author,
        at now: Date
    ) throws(Refusal) -> Letter {
        for name in [name, author.says ?? ""] where name.utf16.count > Self.nameLimit {
            throw .nameTooLong(count: name.utf16.count, limit: Self.nameLimit)
        }
        
        let count = text.utf16.count
        
        guard count <= Self.textLimit else { throw .tooLong(count: count, limit: Self.textLimit) }
        
        return ledger.send(text, to: name, from: author, at: now)
    }
    
    /// The letters that wait under the name, in the order they were sent: as many
    /// as one take gives, and the first whatever it comes to. They do not wait
    /// any more. `size` is how many UTF-16 units a letter is as its reader gets it.
    public mutating func take(
        _ name: String,
        as call: String,
        from caller: Caller,
        at now: Date,
        size: (Letter) -> Int
    ) -> [Letter] {
        let letters = handouts.give(ledger.waiting[name, default: []], under: name, to: call, size: size)
        
        return ledger.take(letters.count, of: name, from: caller, at: now)
    }
    
    /// The caller left before its answer: the letters it was given wait again.
    public mutating func cancel(_ call: String) {
        guard let handout = handouts.takeBack(from: call) else { return }
        
        ledger.putBack(handout.items, to: handout.name)
    }
    
    // MARK: - Private
}
