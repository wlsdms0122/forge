//
//  BrokerTests.swift
//  MailboxTests
//
//  Created by JSilver on 12/26/26.
//

import Foundation
@testable import Mailbox
import Testing

@Suite("Broker Tests")
struct BrokerTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("a take gets the letters of the name in the order they were sent, and empties it alone")
    func takeEmptiesOne() throws {
        // Given
        var sut = Broker(resuming: Ledger())
        try sut.send(["one", "two"], to: "a")
        try sut.send(["other"], to: "b")
        try sut.send(["three"], to: "a")
        
        // When
        let taken = sut.take("a", as: "t-1")
        let again = sut.take("a", as: "t-2")
        
        // Then
        #expect(taken == ["one", "two", "three"])
        #expect(again.isEmpty)
        #expect(sut.ledger.waiting.mapValues { letters in letters.map(\.text) } == ["b": ["other"]])
    }
    
    @Test("a letter keeps who sent it, what they call themselves and when, and a delivery who took it and when")
    func recordsWho() throws {
        // Given
        var sut = Broker(resuming: Ledger())
        let author = Author(caller: .run("r-2", root: "r-1"), says: "lane-2")
        let taker = Caller(run: nil, root: nil, origin: Origin(kind: "rpc"))
        
        // When
        let letter = try sut.send("hello", to: "a", from: author, at: Date(timeIntervalSince1970: 1))
        _ = sut.take("a", as: "t-1", from: taker, at: Date(timeIntervalSince1970: 2)) { _ in 1 }
        
        // Then
        let entry = try #require(sut.ledger.delivered.first)
        #expect(entry.letter == letter)
        #expect(letter.from == author)
        #expect(letter.sentAt == Date(timeIntervalSince1970: 1))
        #expect(entry.to == "a")
        #expect(entry.takenFrom == taker)
        #expect(entry.takenAt == Date(timeIntervalSince1970: 2))
    }
    
    @Test("a take gives the first letters that fit within 9,300 units, and one that is larger alone", arguments: [
        ([4_650, 4_650, 1], [2, 1]),
        ([4_650, 4_651, 1], [1, 2]),
        ([9_301, 1, 1], [1, 2]),
        ([1, 9_301, 1], [1, 1, 1]),
        ([20_000], [1])
    ])
    func takeIsLimited(sizes: [Int], takes: [Int]) throws {
        // Given
        var sut = Broker(resuming: Ledger())
        try sut.send(sizes.map(String.init), to: "a")
        try sut.send(["another"], to: "b")
        
        // When
        let taken = takes.indices.map { index in
            sut.take("a", as: "t-\(index)", from: .run("r", root: "r"), at: .distantPast) { letter in
                Int(letter.text) ?? 0
            }
        }
        
        // Then
        #expect(taken.map(\.count) == takes)
        #expect(taken.joined().map(\.id.number) == Array(1...sizes.count))
        #expect(Array(sut.ledger.waiting.keys) == ["b"])
    }
    
    @Test("what a cancelled take was given waits again ahead of what it left")
    func limitedTakeGoesBack() throws {
        // Given
        var sut = Broker(resuming: Ledger())
        let texts = ["a", "b", "c"].map { character in String(repeating: character, count: 5_000) }
        try sut.send(texts, to: "a")
        let first = sut.take("a", as: "t-1")
        
        // When
        sut.cancel("t-1")
        
        // Then
        #expect(first == [texts[0]])
        #expect(sut.ledger.waiting["a"]?.map(\.text) == texts)
    }
    
    @Test("a name is 1,000 units at most, the reader's and the author's alike", arguments: [
        (1_000, 1_000, true),
        (1_001, 1, false),
        (1, 1_001, false)
    ])
    func longNameIsRefused(to: Int, says: Int, isKept: Bool) {
        // Given
        var sut = Broker(resuming: Ledger())
        let author = Author(caller: .run("r", root: "r"), says: String(repeating: "s", count: says))
        
        // When
        let result = Result {
            try sut.send("text", to: String(repeating: "t", count: to), from: author, at: .distantPast)
        }
        
        // Then
        #expect(((try? result.get()) != nil) == isKept)
        #expect((sut.ledger == Ledger()) == !isKept)
    }
    
    @Test("ids count up over every name")
    func idsCountUp() throws {
        // Given
        var sut = Broker(resuming: Ledger())
        
        // When
        let ids = try sut.send(["one"], to: "a") + sut.send(["two"], to: "b") + sut.send(["three"], to: "a")
        
        // Then
        #expect(ids == ["l-1", "l-2", "l-3"])
    }
    
    @Test("a text is counted in UTF-16 units, 8,000 at most, and one that is longer changes nothing", arguments: [
        ("a", 8_000, true),
        ("a", 8_001, false),
        ("한", 8_000, true),
        ("👍", 4_000, true),
        ("👍", 4_001, false),
        ("\"", 8_000, true)
    ])
    func longTextIsRefused(character: String, count: Int, isKept: Bool) {
        // Given
        var sut = Broker(resuming: Ledger())
        
        // When
        let result = Result { try sut.send([String(repeating: character, count: count)], to: "a") }
        
        // Then
        #expect(((try? result.get()) != nil) == isKept)
        #expect((sut.ledger == Ledger()) == !isKept)
    }
    
    @Test("letters whose taker left wait again in their places, before those sent since")
    func cancelledTakeGoesBack() throws {
        // Given
        var sut = Broker(resuming: Ledger())
        try sut.send(["one", "two"], to: "a")
        _ = sut.take("a", as: "t-1")
        try sut.send(["three"], to: "a")
        
        // When
        sut.cancel("t-1")
        
        // Then
        #expect(sut.ledger.delivered.isEmpty)
        #expect(sut.take("a", as: "t-2") == ["one", "two", "three"])
    }
    
    @Test("of two takes of one name each letter goes to one, and both that leave give them back in order", arguments: [
        ["t-1", "t-2"],
        ["t-2", "t-1"]
    ])
    func contendingTakesShareNothing(leaving: [String]) throws {
        // Given
        var sut = Broker(resuming: Ledger())
        try sut.send(["one", "two"], to: "a")
        let first = sut.take("a", as: "t-1")
        let late = sut.take("a", as: "t-late")
        try sut.send(["three"], to: "a")
        let second = sut.take("a", as: "t-2")
        try sut.send(["four"], to: "a")
        
        // When
        for call in leaving { sut.cancel(call) }
        
        // Then
        #expect(first == ["one", "two"])
        #expect(late.isEmpty)
        #expect(second == ["three"])
        #expect(sut.take("a", as: "t-3") == ["one", "two", "three", "four"])
    }
    
    @Test("a call that left gives back its own letters and no other call's")
    func cancellationIsOfOneCall() throws {
        // Given
        var sut = Broker(resuming: Ledger())
        try sut.send(["one"], to: "a")
        _ = sut.take("a", as: "t-1")
        try sut.send(["two"], to: "a")
        _ = sut.take("a", as: "t-2")
        
        // When
        sut.cancel("t-2")
        
        // Then
        #expect(sut.ledger.delivered.map(\.letter.text) == ["one"])
        #expect(sut.take("a", as: "t-3") == ["two"])
    }
    
    @Test("more letters than the ledger keeps as delivered all go back")
    func largeTakeGoesBack() throws {
        // Given
        var sut = Broker(resuming: Ledger())
        let texts = (1...450).map(String.init)
        try sut.send(texts, to: "a")
        _ = sut.take("a", as: "t-1")
        let kept = sut.ledger.delivered.count
        
        // When
        sut.cancel("t-1")
        
        // Then
        #expect(kept == 200)
        #expect(sut.ledger.delivered.isEmpty)
        #expect(sut.take("a", as: "t-2") == texts)
    }
    
    @Test("the latest two hundred calls that were given letters can give them back, and one before them cannot")
    func handoutsAreLimited() throws {
        // Given
        var sut = Broker(resuming: Ledger())
        for number in 0...200 {
            try sut.send(["\(number)"], to: "a")
            _ = sut.take("a", as: "t-\(number)")
        }
        
        // When
        sut.cancel("t-0")
        sut.cancel("t-1")
        
        // Then
        #expect(sut.take("a", as: "last") == ["1"])
    }
    
    @Test("calls that found nothing do not push out one that was given letters")
    func emptyTakesAreNotHeld() throws {
        // Given
        var sut = Broker(resuming: Ledger())
        try sut.send(["one"], to: "a")
        _ = sut.take("a", as: "t-1")
        for number in 1...300 { _ = sut.take("a", as: "empty-\(number)") }
        
        // When
        sut.cancel("t-1")
        
        // Then
        #expect(sut.take("a", as: "t-2") == ["one"])
    }
    
    @Test("a cancelled send, empty take, call never made or call already cancelled changes nothing")
    func otherCancellationsChangeNothing() throws {
        // Given
        var sut = Broker(resuming: Ledger())
        try sut.send(["one"], to: "a")
        _ = sut.take("b", as: "empty")
        _ = sut.take("a", as: "t-1")
        sut.cancel("t-1")
        let before = sut.ledger
        
        // When
        for call in ["send", "empty", "never", "t-1"] { sut.cancel(call) }
        
        // Then
        #expect(sut.ledger == before)
    }
    
    // MARK: - Public
    // MARK: - Private
}
