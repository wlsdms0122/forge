//
//  BrokerLeaveTests.swift
//  InboxTests
//
//  Created by JSilver on 12/27/26.
//

import Foundation
@testable import Inbox
import Testing

@Suite("Broker Tests, questions that are left")
struct BrokerLeaveTests {
    // MARK: - Property
    private let now = Date(timeIntervalSince1970: 9)
    private let yes = Answer(choice: "yes")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("a question that is left is named at once, and its answer waits under its group until it is taken")
    func answerWaitsUntilTaken() throws {
        // Given
        var sut = Broker.fresh()
        let id = sut.leave("Fiction?")
        let opened = try #require(sut.ledger.open.first)
        
        // When
        let answered = sut.answer(id, yes)
        let waiting = sut.ledger.answered
        let other = sut.taken("day")
        let first = sut.taken()
        let second = sut.taken()
        
        // Then
        let closed = try #require(sut.ledger.closed.first)
        #expect(opened.id == id)
        #expect(opened.isLeft)
        #expect(answered == [Reply(to: ["answer"], .done)])
        #expect(waiting.map(\.question.id) == [id])
        #expect(other?.titles == [])
        #expect(first?.titles == ["Fiction?"])
        #expect(second?.titles == [])
        #expect(sut.ledger.answered.isEmpty)
        #expect(closed.outcome == .answered(yes, from: .person, remembered: false))
        #expect(closed.closedAt == Date(timeIntervalSince1970: 3))
        #expect(closed.taking == Taking(
            answeredAt: Date(timeIntervalSince1970: 2),
            takenFrom: .run("r-reader", root: "r-root")
        ))
    }
    
    @Test("a restart keeps what was left, open and answered, and closes what was asked")
    func leftOutlivesRestart() {
        // Given
        var earlier = Broker.fresh()
        let answered = earlier.leave("answered")
        _ = earlier.answer(answered, yes)
        let open = earlier.leave("open")
        let asked = earlier.open()
        
        // When
        var sut = Broker.fresh(resuming: earlier.ledger, at: now)
        _ = sut.answer(open, yes)
        let taken = sut.taken()
        
        // Then
        #expect(sut.ledger.closed.first?.question.id == asked)
        #expect(sut.ledger.closed.first?.outcome == .unanswered)
        #expect(taken?.titles == ["answered", "open"])
    }
    
    @Test("the answers of a group are taken in the order they came, as many as fit, and the first whatever it comes to")
    func takeIsLimited() {
        // Given
        var sut = Broker.fresh { entry in Int(entry.question.title) ?? 0 }
        let ids = ["4000", "5300", "9400"].map { title in sut.leave(title) }
        
        for id in [ids[1], ids[0], ids[2]] { _ = sut.answer(id, yes) }
        
        // When
        let first = sut.taken()
        let second = sut.taken()
        
        // Then
        #expect(first?.titles == ["5300", "4000"])
        #expect(first?.remaining == 1)
        #expect(second?.titles == ["9400"])
        #expect(second?.remaining == 0)
    }
    
    @Test("answers whose taker left wait again in their places, whichever of two leaves first", arguments: [
        ["one", "two"],
        ["two", "one"]
    ])
    func cancelledTakeGoesBack(leaving: [String]) {
        // Given
        var sut = Broker.fresh { _ in 5_000 }
        
        for title in ["a", "b", "c"] {
            let id = sut.leave(title)
            _ = sut.answer(id, yes)
        }
        
        _ = sut.taken(as: "one")
        _ = sut.taken(as: "two")
        
        // When
        for call in leaving { _ = sut.cancel(call, at: now) }
        
        // Then
        #expect(sut.ledger.answered.map(\.question.title) == ["a", "b", "c"])
        #expect(sut.ledger.closed.isEmpty)
    }
    
    @Test("a remembered answer settles a question that is left, and waits for its taker like any other")
    func rememberedAnswerWaits() throws {
        // Given
        var sut = Broker.fresh()
        let first = sut.leave("first", subject: "push")
        _ = sut.answer(first, yes, remember: true)
        
        // When
        _ = sut.leave("second", subject: "push")
        
        // Then
        let entry = try #require(sut.ledger.answered.last)
        #expect(sut.ledger.open.isEmpty)
        #expect(entry.question.title == "second")
        #expect(entry.answer == yes)
        #expect(entry.answeredFrom == .person)
        #expect(entry.answeredAt == entry.question.askedAt)
        #expect(entry.remembered)
        #expect(sut.taken()?.titles == ["first", "second"])
    }
    
    @Test("a question that is left is withdrawn without an answer, by a run as well")
    func withdrawnQuestionCloses() {
        // Given
        var sut = Broker.fresh()
        let id = sut.leave("Still?")
        
        // When
        let replies = sut.take(
            .withdraw(WithdrawRequest(id: id)),
            as: "withdraw",
            from: .run("r-1", root: "r-0"),
            at: now
        )
        
        // Then
        #expect(replies == [Reply(to: ["withdraw"], .done)])
        #expect(sut.ledger.open.isEmpty)
        #expect(sut.ledger.closed.first?.outcome == .unanswered)
        #expect(sut.taken()?.titles == [])
    }
    
    @Test("a question that was asked, one that is answered and one that never was are not withdrawn")
    func withdrawIsRefused() {
        // Given
        var sut = Broker.fresh()
        let asked = sut.open()
        let answered = sut.leave("Done?")
        _ = sut.answer(answered, yes)
        let ledger = sut.ledger
        
        // When
        let replies = [asked, answered, "none"].flatMap { id in
            sut.take(.withdraw(WithdrawRequest(id: id)), as: id, from: .person, at: now)
        }
        
        // Then
        #expect(replies == [
            Reply(to: [asked], .refusal(.asked(id: asked))),
            Reply(to: [answered], .refusal(.alreadyClosed(id: answered))),
            Reply(to: ["none"], .refusal(.unknownQuestion(id: "none")))
        ])
        #expect(sut.ledger == ledger)
    }
    
    @Test("an answer that waits is not pushed out by the questions that close after it")
    func answeredIsNotLimited() {
        // Given
        var sut = Broker.fresh()
        let kept = sut.leave("kept")
        _ = sut.answer(kept, yes)
        
        // When
        for number in 0..<201 {
            _ = sut.open(as: "ask \(number)")
            _ = sut.cancel("ask \(number)", at: now)
        }
        
        // Then
        #expect(sut.ledger.closed.count == 200)
        #expect(sut.taken()?.titles == ["kept"])
    }
    
    // MARK: - Public
    // MARK: - Private
}
