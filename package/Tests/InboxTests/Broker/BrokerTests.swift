//
//  BrokerTests.swift
//  InboxTests
//
//  Created by JSilver on 12/25/26.
//

import Foundation
@testable import Inbox
import Testing

@Suite("Broker Tests")
struct BrokerTests {
    /// Gives the ids it was made with, in their order.
    private final class IDSequence: @unchecked Sendable {
        // MARK: - Property
        private let lock = NSLock()
        private var ids: [String]
        
        // MARK: - Initializer
        init(_ ids: [String]) {
            self.ids = ids
        }
        
        // MARK: - Public
        func next() -> String {
            lock.withLock { ids.removeFirst() }
        }
        
        // MARK: - Private
    }
    
    // MARK: - Property
    private let now = Date(timeIntervalSince1970: 9)
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("a question gets no reply until it is answered, and holds what it was asked with")
    func questionWaits() throws {
        // Given
        var sut = Broker.fresh()
        let sender = Sender.run("r-1", root: "r-0")
        
        // When
        let replies = sut.take(.ask(.permission()), as: "ask", from: sender, at: now)
        
        // Then
        let question = try #require(sut.ledger.open.first)
        #expect(replies.isEmpty)
        #expect(question.title == "Run a command?")
        #expect(question.body == "git push")
        #expect(question.choices.map(\.id) == ["allow", "deny"])
        #expect(question.group == "session")
        #expect(question.subject == "git push")
        #expect(question.from == sender)
        #expect(question.askedAt == now)
    }
    
    @Test("an answer goes to the one who asked, and closes the question with who answered and when")
    func answerReachesAsker() throws {
        // Given
        var sut = Broker.fresh()
        let id = sut.open(as: "ask")
        let answer = Answer(choice: "deny", text: "not today")
        
        // When
        let replies = sut.answer(id, answer, as: "answer")
        
        // Then
        let closed = try #require(sut.ledger.closed.first)
        #expect(replies == [
            Reply(to: ["ask"], .answer(answer, remembered: false)),
            Reply(to: ["answer"], .done)
        ])
        #expect(sut.ledger.open.isEmpty)
        #expect(closed.question.id == id)
        #expect(closed.outcome == .answered(answer, from: .person, remembered: false))
        #expect(closed.closedAt == Date(timeIntervalSince1970: 2))
    }
    
    @Test("the first answer stands, and a second is refused")
    func firstAnswerStands() {
        // Given
        var sut = Broker.fresh()
        let id = sut.open()
        _ = sut.answer(id, Answer(choice: "allow"))
        let settled = sut.ledger
        
        // When
        let replies = sut.answer(id, Answer(choice: "deny"), as: "late")
        
        // Then
        #expect(replies == [Reply(to: ["late"], .refusal(.alreadyClosed(id: id)))])
        #expect(sut.ledger == settled)
    }
    
    @Test("an answer to a question that never was is refused")
    func unknownQuestionIsRefused() {
        // Given
        var sut = Broker.fresh()
        
        // When
        let replies = sut.answer("none", Answer(choice: "allow"))
        
        // Then
        #expect(replies == [Reply(to: ["answer"], .refusal(.unknownQuestion(id: "none")))])
    }
    
    @Test("an answer from the tree that asked is refused, from the run itself or one it started", arguments: [
        "r-asker",
        "r-child"
    ])
    func ownTreeIsRefused(runID: String) {
        // Given
        var sut = Broker.fresh()
        let id = sut.open(from: .run("r-asker", root: "r-root"))
        
        // When
        let replies = sut.answer(id, Answer(choice: "allow"), from: .run(runID, root: "r-root"))
        
        // Then
        #expect(replies == [Reply(to: ["answer"], .refusal(.sameRoot(rootID: "r-root")))])
        #expect(sut.ledger.open.map(\.id) == [id])
    }
    
    @Test("an answer from another tree is taken, and one outside every run answers what one outside asked")
    func otherSendersAnswer() {
        // Given
        var sut = Broker.fresh()
        let first = sut.open(as: "first", from: .run("r-asker", root: "r-root"))
        let second = sut.open(as: "second", from: .person)
        
        // When
        let fromTree = sut.answer(first, Answer(choice: "allow"), from: .run("r-2", root: "r-other"))
        let fromPerson = sut.answer(second, Answer(choice: "allow"), from: .person)
        
        // Then
        #expect(fromTree.last?.content == .done)
        #expect(fromPerson.last?.content == .done)
    }
    
    @Test("an answer that does not fit the choices is refused, and the question stays open", arguments: [
        (["allow", "deny"], Answer(choice: "maybe")),
        (["allow", "deny"], Answer(text: "yes")),
        (["allow", "deny"], Answer()),
        ([], Answer(choice: "allow")),
        ([], Answer(text: "")),
        ([], Answer())
    ])
    func unfitAnswerIsRefused(choices: [String], answer: Answer) {
        // Given
        var sut = Broker.fresh()
        let id = sut.open(.permission(choices: choices))
        
        // When
        let replies = sut.answer(id, answer)
        
        // Then
        #expect(sut.ledger.open.map(\.id) == [id])
        guard case .refusal(.unfitAnswer) = replies.first?.content else {
            Issue.record("expected a refusal, got \(replies)")
            
            return
        }
    }
    
    @Test("a question without choices takes a text")
    func textAnswers() {
        // Given
        var sut = Broker.fresh()
        let id = sut.open(.permission(choices: []))
        
        // When
        let replies = sut.answer(id, Answer(text: "atlas"))
        
        // Then
        #expect(replies.first == Reply(to: ["ask"], .answer(Answer(text: "atlas"), remembered: false)))
    }
    
    @Test("a question whose caller stopped waiting closes as unanswered")
    func cancelledQuestionIsUnanswered() {
        // Given
        var sut = Broker.fresh()
        let id = sut.open(as: "ask")
        
        // When
        let replies = sut.cancel("ask", at: now)
        
        // Then
        #expect(replies.isEmpty)
        #expect(sut.ledger.open.isEmpty)
        #expect(sut.ledger.closed.map(\.question.id) == [id])
        #expect(sut.ledger.closed.first?.outcome == .unanswered)
        #expect(sut.ledger.closed.first?.closedAt == now)
    }
    
    @Test("a cancellation of a call already settled changes nothing")
    func lateCancellationIsPassedOver() {
        // Given
        var sut = Broker.fresh()
        _ = sut.answer(sut.open(as: "ask"), Answer(choice: "allow"))
        let settled = sut.ledger
        
        // When
        let replies = sut.cancel("ask", at: now)
        
        // Then
        #expect(replies.isEmpty)
        #expect(sut.ledger == settled)
    }
    
    @Test("a broker that takes up a ledger closes what it held open as unanswered")
    func resumingClosesOpen() {
        // Given
        var earlier = Broker.fresh()
        let answered = earlier.open(as: "first")
        _ = earlier.answer(answered, Answer(choice: "allow"), remember: true)
        let left = earlier.open(.permission(subject: "git pull"), as: "second")
        
        // When
        let sut = Broker(resuming: earlier.ledger, at: now)
        
        // Then
        #expect(sut.ledger.open.isEmpty)
        #expect(sut.ledger.closed.map(\.question.id) == [answered, left])
        #expect(sut.ledger.closed.last?.outcome == .unanswered)
        #expect(sut.ledger.remembered == earlier.ledger.remembered)
        #expect(sut.ledger.revision > earlier.ledger.revision)
    }
    
    @Test("a broker that takes up a ledger with nothing open leaves the revision as it was")
    func resumingKeepsRevision() {
        // Given
        var earlier = Broker.fresh()
        _ = earlier.answer(earlier.open(), Answer(choice: "allow"))
        
        // When
        let sut = Broker(resuming: earlier.ledger, at: now)
        
        // Then
        #expect(sut.ledger == earlier.ledger)
    }
    
    @Test("list returns the ledger at once")
    func listReturnsLedger() {
        // Given
        var sut = Broker.fresh()
        _ = sut.open()
        
        // When
        let replies = sut.take(.list, as: "list", from: .person, at: now)
        
        // Then
        #expect(replies == [Reply(to: ["list"], .ledger(sut.ledger))])
    }
    
    @Test("wait returns at once where the revision is another, behind or ahead", arguments: [0, 7])
    func waitReturnsOnOtherRevision(revision: Int) {
        // Given
        var sut = Broker.fresh()
        _ = sut.open()
        
        // When
        let replies = sut.take(
            .wait(WaitRequest(revision: revision)),
            as: "wait",
            from: .person,
            at: now
        )
        
        // Then
        #expect(replies == [Reply(to: ["wait"], .ledger(sut.ledger))])
    }
    
    @Test("every wait at the current revision is told of the next change, once and together")
    func waitsAreWokenByChange() {
        // Given
        var sut = Broker.fresh()
        let current = Request.wait(WaitRequest(revision: sut.ledger.revision))
        let first = sut.take(current, as: "first", from: .person, at: now)
        let second = sut.take(current, as: "second", from: .person, at: now)
        
        // When
        let opened = sut.take(.ask(.permission()), as: "ask", from: .run("r", root: "r"), at: now)
        let ledger = sut.ledger
        let cancelled = sut.cancel("ask", at: now)
        
        // Then
        #expect(first.isEmpty)
        #expect(second.isEmpty)
        #expect(opened == [Reply(to: ["first", "second"], .ledger(ledger))])
        #expect(cancelled.isEmpty)
    }
    
    @Test("an answer, a cancellation and a forgetting each wake a wait")
    func eachChangeWakes() {
        // Given
        var sut = Broker.fresh()
        let answered = sut.open(as: "first")
        _ = sut.open(as: "second")
        
        // When
        _ = sut.take(.wait(WaitRequest(revision: sut.ledger.revision)), as: "w1", from: .person, at: now)
        let answer = sut.answer(answered, Answer(choice: "allow"), remember: true)
        _ = sut.take(.wait(WaitRequest(revision: sut.ledger.revision)), as: "w2", from: .person, at: now)
        let cancellation = sut.cancel("second", at: now)
        _ = sut.take(.wait(WaitRequest(revision: sut.ledger.revision)), as: "w3", from: .person, at: now)
        let forgetting = sut.take(
            .forget(ForgetRequest(group: "session")),
            as: "forget",
            from: .person,
            at: now
        )
        
        // Then
        #expect(answer.last?.calls == ["w1"])
        #expect(cancellation.last?.calls == ["w2"])
        #expect(forgetting.last?.calls == ["w3"])
    }
    
    @Test("a refused request wakes no wait, and neither does a list")
    func nothingChangedWakesNoOne() {
        // Given
        var sut = Broker.fresh()
        _ = sut.take(.wait(WaitRequest(revision: 0)), as: "wait", from: .person, at: now)
        
        // When
        let refused = sut.answer("none", Answer(choice: "allow"))
        let listed = sut.take(.list, as: "list", from: .person, at: now)
        
        // Then
        #expect(refused.flatMap(\.calls) == ["answer"])
        #expect(listed.flatMap(\.calls) == ["list"])
    }
    
    @Test("a wait whose caller left is not told")
    func cancelledWaitIsDropped() {
        // Given
        var sut = Broker.fresh()
        _ = sut.take(.wait(WaitRequest(revision: 0)), as: "wait", from: .person, at: now)
        
        // When
        let cancelled = sut.cancel("wait", at: now)
        let opened = sut.take(.ask(.permission()), as: "ask", from: .person, at: now)
        
        // Then
        #expect(cancelled.isEmpty)
        #expect(opened.isEmpty)
    }
    
    @Test("a remembered answer is given at once to the same subject of the group, and the question is closed with it")
    func rememberedAnswerIsGiven() throws {
        // Given
        var sut = Broker.fresh()
        let answer = Answer(choice: "allow", text: "go on")
        _ = sut.answer(sut.open(), answer, remember: true)
        
        // When
        let replies = sut.take(.ask(.permission()), as: "again", from: .run("r-9", root: "r-9"), at: now)
        
        // Then
        let closed = try #require(sut.ledger.closed.last)
        #expect(replies == [Reply(to: ["again"], .answer(answer, remembered: true))])
        #expect(sut.ledger.open.isEmpty)
        #expect(closed.question.from == .run("r-9", root: "r-9"))
        #expect(closed.outcome == .answered(answer, from: .person, remembered: true))
    }
    
    @Test("a remembered answer is not given to another subject, another group, or a question without one", arguments: [
        AskRequest.permission(subject: "git push --force"),
        .permission(group: "other"),
        .permission(group: nil),
        .permission(subject: nil)
    ])
    func otherQuestionsAreAsked(parameters: AskRequest) {
        // Given
        var sut = Broker.fresh()
        _ = sut.answer(sut.open(), Answer(choice: "allow"), remember: true)
        
        // When
        let replies = sut.take(.ask(parameters), as: "other", from: .person, at: now)
        
        // Then
        #expect(replies.isEmpty)
        #expect(sut.ledger.open.count == 1)
    }
    
    @Test("a remembered answer that is none of the choices offered now is not given")
    func unfitRememberedAnswerIsNotGiven() {
        // Given
        var sut = Broker.fresh()
        _ = sut.answer(sut.open(), Answer(choice: "allow"), remember: true)
        
        // When
        let replies = sut.take(
            .ask(.permission(choices: ["yes", "no"])),
            as: "other",
            from: .person,
            at: now
        )
        
        // Then
        #expect(replies.isEmpty)
        #expect(sut.ledger.open.count == 1)
    }
    
    @Test("an answer is not remembered unless it says so")
    func plainAnswerIsNotRemembered() {
        // Given
        var sut = Broker.fresh()
        
        // When
        _ = sut.answer(sut.open(), Answer(choice: "allow"))
        
        // Then
        #expect(sut.ledger.remembered.isEmpty)
    }
    
    @Test("an answer to remember is refused where the question has no group or no subject", arguments: [
        AskRequest.permission(group: nil),
        .permission(subject: nil)
    ])
    func rememberNeedsGroupAndSubject(parameters: AskRequest) {
        // Given
        var sut = Broker.fresh()
        let id = sut.open(parameters)
        
        // When
        let replies = sut.answer(id, Answer(choice: "allow"), remember: true)
        
        // Then
        #expect(replies == [Reply(to: ["answer"], .refusal(.notRememberable(id: id)))])
        #expect(sut.ledger.open.map(\.id) == [id])
    }
    
    @Test("the last answer remembered for a subject takes the place of the one before")
    func laterRememberedAnswerReplaces() {
        // Given
        var sut = Broker.fresh()
        let first = sut.open(as: "first")
        let second = sut.open(as: "second")
        
        // When
        _ = sut.answer(first, Answer(choice: "allow"), remember: true)
        _ = sut.answer(second, Answer(choice: "deny"), remember: true)
        
        // Then
        #expect(sut.ledger.remembered.map(\.answer.choice) == ["deny"])
    }
    
    @Test("forget drops one subject, or the whole group without one", arguments: [
        ("git push", ["git pull"]),
        (nil, [])
    ] as [(String?, [String])])
    func forgetDrops(subject: String?, left: [String]) {
        // Given
        var sut = Broker.fresh()
        _ = sut.answer(sut.open(), Answer(choice: "allow"), remember: true)
        _ = sut.answer(sut.open(.permission(subject: "git pull")), Answer(choice: "allow"), remember: true)
        
        // When
        let replies = sut.take(
            .forget(ForgetRequest(group: "session", subject: subject)),
            as: "forget",
            from: .person,
            at: now
        )
        
        // Then
        #expect(replies == [Reply(to: ["forget"], .done)])
        #expect(sut.ledger.remembered.map(\.subject) == left)
    }
    
    @Test("forget is refused from the tree that asked, and nothing of the group is dropped")
    func ownTreeForgetsNothing() {
        // Given
        var sut = Broker.fresh()
        let other = sut.open(.permission(subject: "git pull"), from: .run("r-2", root: "r-2"))
        _ = sut.answer(other, Answer(choice: "deny"), remember: true)
        _ = sut.answer(sut.open(from: .run("r-1", root: "r-1")), Answer(choice: "deny"), remember: true)
        
        // When
        let replies = sut.take(
            .forget(ForgetRequest(group: "session")),
            as: "forget",
            from: .run("r-3", root: "r-1"),
            at: now
        )
        
        // Then
        #expect(replies == [Reply(to: ["forget"], .refusal(.sameRoot(rootID: "r-1")))])
        #expect(sut.ledger.remembered.count == 2)
    }
    
    @Test("forget is refused where nothing is remembered")
    func forgettingNothingIsRefused() {
        // Given
        var sut = Broker.fresh()
        
        // When
        let replies = sut.take(
            .forget(ForgetRequest(group: "typo")),
            as: "forget",
            from: .person,
            at: now
        )
        
        // Then
        #expect(replies.first?.content == .refusal(.nothingRemembered(group: "typo", subject: nil)))
    }
    
    @Test("a question is not given the id of one the ledger still holds")
    func idIsUnused() {
        // Given
        let ids = IDSequence(["same", "same", "other"])
        var sut = Broker(resuming: Ledger(), at: now) { ids.next() }
        
        // When
        let first = sut.open(as: "first")
        let second = sut.open(as: "second")
        
        // Then
        #expect(first == "same")
        #expect(second == "other")
    }
    
    // MARK: - Public
    // MARK: - Private
}
