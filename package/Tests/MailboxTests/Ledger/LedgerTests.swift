//
//  LedgerTests.swift
//  MailboxTests
//
//  Created by JSilver on 12/26/26.
//

import Foundation
@testable import Mailbox
import Testing

@Suite("Ledger Tests")
struct LedgerTests {
    // MARK: - Property
    private let author = Author(caller: .run("r-2", root: "r-1"), says: "lane-2")
    private let person = Caller(run: nil, root: nil, origin: Origin(kind: "rpc"))
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("a ledger reads back from its JSON as it was, and goes on numbering where it was")
    func readsBack() throws {
        // Given
        var ledger = Ledger()
        _ = ledger.send("one", to: "a", from: author, at: Date(timeIntervalSince1970: 1))
        _ = ledger.send("two", to: "b", from: author, at: Date(timeIntervalSince1970: 2))
        _ = ledger.take(.max, of: "b", from: person, at: Date(timeIntervalSince1970: 3))
        
        // When
        var sut = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger))
        
        // Then
        #expect(sut == ledger)
        #expect(sut.send("three", to: "b", from: author, at: .distantPast).id.description == "l-3")
    }
    
    @Test("a number is not given again once its letter is in neither list")
    func numberIsNotReused() throws {
        // Given
        var ledger = Ledger()
        _ = ledger.send("early", to: "early", from: author, at: .distantPast)
        for _ in 1...200 { _ = ledger.send("x", to: "late", from: author, at: .distantPast) }
        let last = ledger.send("last", to: "last", from: author, at: .distantPast)
        _ = ledger.take(.max, of: "last", from: person, at: .distantPast)
        _ = ledger.take(.max, of: "late", from: person, at: .distantPast)
        
        // When
        var sut = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger))
        let next = sut.send("next", to: "a", from: author, at: .distantPast)
        
        // Then
        #expect(!sut.delivered.contains { entry in entry.letter.id == last.id })
        #expect(next.id > last.id)
    }
    
    @Test("the latest two hundred delivered letters are kept, the latest last")
    func deliveredIsLimited() {
        // Given
        var sut = Ledger()
        
        // When
        for number in 1...203 {
            _ = sut.send("\(number)", to: "a", from: author, at: .distantPast)
            _ = sut.take(.max, of: "a", from: person, at: .distantPast)
        }
        
        // Then
        #expect(sut.delivered.count == 200)
        #expect(sut.delivered.first?.letter.text == "4")
        #expect(sut.delivered.last?.letter.text == "203")
    }
    
    @Test("a name nothing waits for is not in the ledger")
    func emptyNameIsGone() {
        // Given
        var sut = Ledger()
        _ = sut.send("one", to: "a", from: author, at: .distantPast)
        
        // When
        _ = sut.take(.max, of: "a", from: person, at: .distantPast)
        _ = sut.take(.max, of: "never", from: person, at: .distantPast)
        
        // Then
        #expect(sut.waiting.isEmpty)
    }
    
    // MARK: - Public
    // MARK: - Private
}
