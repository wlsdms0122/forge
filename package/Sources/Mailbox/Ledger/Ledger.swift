//
//  Ledger.swift
//  Mailbox
//
//  Created by JSilver on 12/26/26.
//

import Foundation

/// Every letter that waits, under the name it was sent to, and those lately delivered.
public struct Ledger: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case lastNumber = "last_number"
        case waiting
        case delivered
    }
    
    // MARK: - Property
    private static let deliveredLimit = 200
    
    /// The number of the letter sent last, which may be in neither list any more.
    private var lastNumber = 0
    /// In the order they were sent. A name nothing waits for is not in it.
    public private(set) var waiting: [String: [Letter]] = [:]
    /// The latest is last.
    public private(set) var delivered: [DeliveredLetter] = []
    
    // MARK: - Initializer
    public init() {}
    
    // MARK: - Public
    mutating func send(_ text: String, to name: String, from author: Author, at now: Date) -> Letter {
        lastNumber += 1
        
        let letter = Letter(id: LetterID(number: lastNumber), from: author, sentAt: now, text: text)
        waiting[name, default: []].append(letter)
        
        return letter
    }
    
    /// The letters sent first under the name, `count` of them where as many wait.
    mutating func take(_ count: Int, of name: String, from caller: Caller, at now: Date) -> [Letter] {
        let all = waiting[name, default: []]
        let letters = Array(all.prefix(count))
        
        waiting[name] = letters.count < all.count ? Array(all.dropFirst(count)) : nil
        
        delivered += letters.map { letter in
            DeliveredLetter(letter: letter, to: name, takenAt: now, takenFrom: caller)
        }
        delivered.removeFirst(max(0, delivered.count - Self.deliveredLimit))
        
        return letters
    }
    
    /// Has letters that were taken wait again, each in its place among those
    /// that wait by now.
    mutating func putBack(_ letters: [Letter], to name: String) {
        let returned = Set(letters.map(\.id))
        
        delivered.removeAll { entry in returned.contains(entry.letter.id) }
        waiting[name] = (letters + waiting[name, default: []]).sorted { $0.id < $1.id }
    }
    
    // MARK: - Private
}
