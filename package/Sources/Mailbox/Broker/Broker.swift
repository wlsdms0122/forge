//
//  Broker.swift
//  Mailbox
//
//  Created by JSilver on 12/26/26.
//

import Foundation

/// Stands between those who send and those who take. What a name is, and
/// whether anyone takes under it, is not known here.
public struct Broker {
    // MARK: - Property
    /// Forge counts the texts it hands an agent in the same units, up to 10,000
    /// for one text: a letter at the limit fits with what is written around it.
    private static let textLimit = 8_000
    private static let nameLimit = 1_000
    /// What the letters of one take come to. It leaves room within the same
    /// 10,000 for what a workflow says of them, and a letter of plain text at
    /// both limits above fits in it with its other fields.
    private static let takeLimit = 9_300
    private static let handoutLimit = 200
    
    public private(set) var ledger: Ledger
    
    /// The latest calls that were given letters, the latest last. Whether an
    /// answer arrived is never said, only that its caller had left before it.
    /// The letters are held whole, since the ledger lets go of older ones.
    private var handouts: [Handout] = []
    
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
        var total = 0
        let fitting = ledger.waiting[name, default: []].prefix { letter in
            total += size(letter)
            
            return total <= Self.takeLimit
        }
        let letters = ledger.take(max(1, fitting.count), of: name, from: caller, at: now)
        
        guard !letters.isEmpty else { return [] }
        
        handouts.append(Handout(call: call, name: name, letters: letters))
        handouts.removeFirst(max(0, handouts.count - Self.handoutLimit))
        
        return letters
    }
    
    /// The caller left before its answer: the letters it was given wait again.
    public mutating func cancel(_ call: String) {
        guard let index = handouts.firstIndex(where: { handout in handout.call == call }) else { return }
        
        let handout = handouts.remove(at: index)
        
        ledger.putBack(handout.letters, to: handout.name)
    }
    
    // MARK: - Private
}
