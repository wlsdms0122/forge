//
//  LedgerTests.swift
//  InboxTests
//
//  Created by JSilver on 12/25/26.
//

import Foundation
@testable import Inbox
import Testing

@Suite("Ledger Tests")
struct LedgerTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("the latest two hundred closed questions are kept, the latest last")
    func closedIsLimited() {
        // Given
        var sut = Ledger()
        
        // When
        for number in 1...203 {
            _ = sut.ask(question("q\(number)"))
            sut.withdraw("q\(number)", at: Date(timeIntervalSince1970: Double(number)))
        }
        
        // Then
        #expect(sut.closed.count == 200)
        #expect(sut.closed.first?.question.id == "q4")
        #expect(sut.closed.last?.question.id == "q203")
    }
    
    @Test("a ledger reads back from its JSON as it was")
    func readsBack() throws {
        // Given
        var sut = Ledger()
        _ = sut.ask(question("answered"))
        _ = sut.ask(question("left"))
        _ = sut.ask(question("open"))
        try sut.answer(
            "answered",
            with: Answer(choice: "allow", text: "once"),
            remember: true,
            from: .person,
            at: Date(timeIntervalSince1970: 5)
        )
        sut.withdraw("left", at: Date(timeIntervalSince1970: 6))
        
        // When
        let read = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(sut))
        
        // Then
        #expect(read == sut)
    }
    
    @Test("a closed question is written as the question with its end beside it")
    func closedIsFlat() throws {
        // Given
        var sut = Ledger()
        _ = sut.ask(question("answered"))
        _ = sut.ask(question("left"))
        try sut.answer(
            "answered",
            with: Answer(choice: "allow"),
            remember: false,
            from: .run("r-2", root: "r-2"),
            at: Date(timeIntervalSince1970: 5)
        )
        sut.withdraw("left", at: Date(timeIntervalSince1970: 6))
        
        // When
        let written = try JSONSerialization.jsonObject(with: JSONEncoder().encode(sut.closed))
        
        // Then
        let entries = try #require(written as? [[String: Any]])
        #expect(entries.map { entry in entry["id"] as? String } == ["answered", "left"])
        #expect(entries.map { entry in entry["outcome"] as? String } == ["answered", "unanswered"])
        #expect((entries[0]["answer"] as? [String: String]) == ["choice": "allow"])
        #expect((entries[0]["answered_from"] as? [String: Any])?["run_id"] as? String == "r-2")
        #expect((entries[0]["from"] as? [String: Any])?["root_id"] as? String == "r-0")
        #expect(entries[1]["answer"] == nil)
    }
    
    // MARK: - Public
    // MARK: - Private
    private func question(_ id: String) -> Question {
        Question(
            id: id,
            group: "session",
            title: "Run a command?",
            body: nil,
            choices: [Choice(id: "allow", title: "Allow")],
            subject: id,
            from: .run("r-1", root: "r-0"),
            askedAt: Date(timeIntervalSince1970: 0)
        )
    }
}
