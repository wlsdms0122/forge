//
//  MailboxReportTests.swift
//  MailboxCLITests
//
//  Created by JSilver on 12/26/26.
//

import Foundation
import Mailbox
@testable import MailboxCLI
import Testing

@Suite("MailboxReport Tests")
struct MailboxReportTests {
    // MARK: - Property
    private let sut = MailboxReport(timeZone: .gmt)
    private let person = Caller(run: nil, root: nil, origin: Origin(kind: "rpc"))
    private let run = Caller(run: "r-1", root: "r-0", origin: Origin(kind: "workflow", id: "r-0"))
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("what waits comes last and whole, by name, and what was delivered with its first line")
    func showsList() throws {
        // Given
        var broker = Broker(resuming: Ledger())
        _ = try broker.send(
            "read\nalready",
            to: "a",
            from: Author(caller: run, says: "lane-2"),
            at: Date(timeIntervalSince1970: 0)
        )
        _ = broker.take("a", as: "t-1", from: run, at: Date(timeIntervalSince1970: 60)) { _ in 1 }
        _ = try broker.send(
            "late",
            to: "b",
            from: Author(caller: person, says: nil),
            at: Date(timeIntervalSince1970: 120)
        )
        _ = try broker.send(
            "one\ntwo",
            to: "a",
            from: Author(caller: run, says: nil),
            at: Date(timeIntervalSince1970: 180)
        )
        
        // When
        let text = sut.text(of: ListResult(broker.ledger))
        
        // Then
        #expect(text == """
            delivered
              l-1  01-01 00:00  run r-1 "lane-2" to a  taken 01-01 00:01
                  | read (and 1 more)

            waiting
              l-3  01-01 00:03  run r-1 to a
                  | one
                  | two
              l-2  01-01 00:02  no run to b
                  | late
            """)
    }
    
    @Test("a mailbox nothing waits in says so, and so does a take that found nothing")
    func empty() {
        // Given
        let list = ListResult(Ledger())
        let taken = TakeResult(letters: [], remaining: 0)
        
        // When
        let texts = [sut.text(of: list), sut.text(of: taken)]
        
        // Then
        #expect(texts == ["waiting\n  none", "none"])
    }
    
    @Test("no text a program chose moves the cursor: the letter, the name it is for, or what its author says it is")
    func controlsAreShown() throws {
        // Given
        var broker = Broker(resuming: Ledger())
        let author = Author(caller: run, says: "s\u{1b}[2K")
        _ = try broker.send("t\u{1b}[2K", to: "n\u{1b}[2K", from: author, at: .distantPast)
        let list = ListResult(broker.ledger)
        let letters = broker.take("n\u{1b}[2K", as: "t-1", from: person, at: .distantPast) { _ in 1 }
        
        // When
        let texts = [
            sut.text(of: list),
            sut.text(of: TakeResult(letters: letters.map { letter in TakenLetter(letter) }, remaining: 3))
        ]
        
        // Then
        #expect(texts.allSatisfy { text in !text.unicodeScalars.contains("\u{1b}") })
        #expect(texts[0].contains("t\\u{1b}[2K"))
        #expect(texts[0].contains("n\\u{1b}[2K"))
        #expect(texts[0].contains("s\\u{1b}[2K"))
        #expect(texts[1].hasSuffix("\n3 more wait"))
        #expect(texts[1].contains("t\\u{1b}[2K") && texts[1].contains("s\\u{1b}[2K"))
    }
    
    // MARK: - Public
    // MARK: - Private
}
