//
//  LedgerReportTests.swift
//  InboxCLITests
//
//  Created by JSilver on 12/25/26.
//

import Foundation
import Inbox
@testable import InboxCLI
import Testing

@Suite("LedgerReport Tests")
struct LedgerReportTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("what is open comes last, with what it takes to answer it")
    func showsLedger() throws {
        // Given
        let sut = LedgerReport(try Ledger.sample(body: "git push\n--tags"), timeZone: .gmt)
        
        // When
        let text = sut.text
        
        // Then
        #expect(text == """
            remembered
              session  answered  allow

            closed
              answered  01-01 00:01  Run a command?  allow
                  | git push (and 1 more)
              left  01-01 00:02  Run a command?  unanswered
                  | git push (and 1 more)

            open
              open  01-01 00:00  Run a command?
                  | git push
                  | --tags
                  allow: Allow
                  deny: Deny
                  group session
                  from run r-1
            """)
    }
    
    @Test("an answer no one has taken stands before what is open, and a question that was left says so")
    func showsAnswered() throws {
        // Given
        let sut = LedgerReport(try Ledger.left(), timeZone: .gmt)
        
        // When
        let text = sut.text
        
        // Then
        #expect(text == """
            answered, not taken yet
              kept  01-01 00:01  Which?  "this"  group night

            open
              open  01-01 00:00  Which?
                  group night
                  left by run r-1
            """)
    }
    
    @Test("an empty ledger says that nothing is open")
    func emptyLedger() {
        // Given
        let sut = LedgerReport(Ledger(), timeZone: .gmt)
        
        // When
        let text = sut.text
        
        // Then
        #expect(text == "open\n  none")
    }
    
    @Test("a character that would move the cursor or turn the text around is shown as its number")
    func controlsAreShown() throws {
        // Given
        let sut = LedgerReport(
            try Ledger.sample(title: "Run \u{1b}[2K?", body: "rm -rf /\u{8}ls\r\u{202e}sl"),
            timeZone: .gmt
        )
        
        // When
        let text = sut.text
        
        // Then
        #expect(text.contains("Run \\u{1b}[2K?"))
        #expect(text.contains("| rm -rf /\\u{8}ls\n"))
        #expect(text.contains("| \\u{202e}sl"))
        #expect(!text.unicodeScalars.contains("\u{1b}"))
    }
    
    // MARK: - Public
    // MARK: - Private
}
