//
//  BoardTests.swift
//  JobTests
//
//  Created by JSilver on 12/28/26.
//

import Foundation
@testable import Job
import Testing

@Suite("Board Tests")
struct BoardTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Lifecycle
    // MARK: - Test
    @Test("a new plan is numbered after the numbers it writes")
    func planIsNumbered() throws {
        // Given
        var sut = Board.empty
        
        // When
        let ticket = try sut.make("a", plan: [
            PlanItemDraft(description: "x"),
            PlanItemDraft(id: 4, description: "y", status: .doing),
            PlanItemDraft(description: "z")
        ])
        
        // Then
        #expect(ticket.plan.map(\.id) == [5, 4, 6])
        #expect(ticket.plan.map(\.status) == [nil, .doing, nil])
    }
    
    @Test("a ticket that says it wrong is not made", arguments: [
        (TicketDraft(title: " "), Refusal.blank("title")),
        (TicketDraft(title: "t", references: [Reference(address: "")]), .blank("ref")),
        (TicketDraft(title: "t", plan: [PlanItemDraft(description: "")]), .blank("desc")),
        (TicketDraft(title: "t", plan: [PlanItemDraft(id: 0, description: "x")]), .itemBelowOne(0)),
        (
            TicketDraft(title: "t", plan: [PlanItemDraft(id: 2, description: "x"), PlanItemDraft(id: 2, description: "y")]),
            .itemTwice(2)
        ),
        (
            TicketDraft(title: "t", plan: [PlanItemDraft(id: .max, description: "x"), PlanItemDraft(description: "y")]),
            .noNumberLeft
        ),
        (TicketDraft(title: "t", parentJob: "none"), .missing("none")),
        (TicketDraft(id: "KEPT", title: "t"), .taken("KEPT")),
        (TicketDraft(id: "broken", title: "t"), .taken("broken"))
    ])
    func wrongDraft(draft: TicketDraft, refusal: Refusal) throws {
        // Given
        var sut = Board(resuming: [], unreadable: ["broken"])
        try sut.make("kept")
        
        // When
        #expect(throws: refusal) { try sut.create(draft, by: .person, at: .start) }
        
        // Then
        #expect(sut.list(TicketFilter()).map(\.id) == ["kept"])
    }
    
    @Test("a reference a new ticket writes twice is one, with the note written last")
    func referencesAreAdded() throws {
        // Given
        var sut = Board.empty
        
        // When
        let ticket = try sut.make("a", references: [
            Reference(address: "r"),
            Reference(address: "q", note: "old"),
            Reference(address: "r", note: "why"),
            Reference(address: "q", note: "new"),
            Reference(address: "q")
        ])
        
        // Then
        #expect(ticket.references == [Reference(address: "r", note: "why"), Reference(address: "q", note: "new")])
    }
    
    @Test("a ticket names its parent as the parent spells its id")
    func parentIsSpelledOneWay() throws {
        // Given
        var sut = Board.empty
        try sut.make("Parent")
        
        // When
        let ticket = try sut.make("a", parent: "pARENT")
        
        // Then
        #expect(ticket.parentJob?.description == "Parent")
    }
    
    @Test("an update writes what it holds and leaves the rest")
    func updateWrites() throws {
        // Given
        var sut = Board.empty
        try sut.make("a", plan: [PlanItemDraft(description: "x", status: .todo)], references: [Reference(address: "r", note: "old")])
        
        // When
        _ = try sut.update(
            TicketChange(id: "a", note: "n", reference: Reference(address: "r"), item: PlanItemChange(id: 1, status: .done)),
            by: .run("r-1"),
            at: Date(timeIntervalSince1970: 5)
        )
        let ticket = try sut.update(
            TicketChange(id: "a", reference: Reference(address: "r", note: "new"), item: PlanItemChange(id: 3, description: "y")),
            by: .person,
            at: Date(timeIntervalSince1970: 6)
        )
        
        // Then
        #expect(ticket.plan == [PlanItem(id: 1, description: "x", status: .done), PlanItem(id: 3, description: "y", status: nil)])
        #expect(ticket.references == [Reference(address: "r", note: "new")])
        #expect(ticket.comments == [Comment(ts: Date(timeIntervalSince1970: 5), by: .run("r-1"), note: "n")])
        #expect(ticket.createdBy == .person)
        #expect(ticket.updatedAt == Date(timeIntervalSince1970: 6))
        #expect(ticket.status == nil)
    }
    
    @Test("an update that is refused writes nothing of it", arguments: [
        (TicketChange(id: "a", note: "n", item: PlanItemChange(id: 9)), Refusal.newItemWithoutDescription(9)),
        (TicketChange(id: "a", note: "n", item: PlanItemChange(id: 0, description: "x")), .itemBelowOne(0)),
        (TicketChange(id: "a", note: "n", reference: Reference(address: " ")), .blank("ref")),
        (TicketChange(id: "b", note: "n"), .missing("b")),
        (TicketChange(id: "broken", note: "n"), .unreadable("broken"))
    ])
    func refusedUpdate(change: TicketChange, refusal: Refusal) throws {
        // Given
        var sut = Board(resuming: [], unreadable: ["broken"])
        let ticket = try sut.make("a")
        
        // When
        #expect(throws: refusal) { try sut.update(change, by: .run("r-1"), at: .start) }
        
        // Then
        #expect(try sut.ticket("a") == ticket)
        #expect(!sut.hasActiveRuns(seenFrom: nil))
    }
    
    @Test("a run takes a ticket up once, and does not count to itself")
    func runTakesUp() throws {
        // Given
        var sut = Board.empty
        try sut.make("a")
        
        // When
        _ = try sut.update(TicketChange(id: "a"), by: .run("r-1"), at: .start)
        let ticket = try sut.update(TicketChange(id: "a"), by: .run("r-1"), at: .start)
        
        // Then
        #expect(ticket.runs.map(\.run) == ["r-1"])
        #expect(sut.activeRuns(of: ticket, seenFrom: nil) == ["r-1"])
        #expect(sut.activeRuns(of: ticket, seenFrom: "r-1").isEmpty)
        #expect(sut.hasActiveRuns(seenFrom: "r-2"))
        #expect(!sut.hasActiveRuns(seenFrom: "r-1"))
    }
    
    @Test("the end of a run is on every ticket it took up, and is no update of them")
    func endOfARun() throws {
        // Given
        var sut = Board.empty
        for id in ["a", "b", "c"] as [TicketID] { try sut.make(id) }
        for id in ["a", "b"] as [TicketID] {
            _ = try sut.update(TicketChange(id: id), by: .run("r-1"), at: .start)
        }
        let failure = RunFailure(type: "RunCancelled", message: "m")
        
        // When
        let changed = sut.end("r-1", as: .failed(at: Date(timeIntervalSince1970: 9), failure))
        let again = sut.end("r-1", as: .unknown)
        
        // Then
        #expect(Set(changed.map(\.id)) == ["a", "b"])
        #expect(again.isEmpty)
        #expect(changed.allSatisfy { ticket in
            ticket.runs[0].result == .failed && ticket.runs[0].error == failure
                && ticket.runs[0].endedAt == Date(timeIntervalSince1970: 9) && ticket.updatedAt == .start
        })
    }
    
    @Test("a run that neither goes nor is known to have ended is over, however a board was resumed")
    func settle() throws {
        // Given
        var before = Board.empty
        try before.make("a")
        for run in ["goes", "ended", "lost"] {
            _ = try before.update(TicketChange(id: "a"), by: .run(run), at: .start)
        }
        var sut = Board(resuming: before.list(TicketFilter()), unreadable: [])
        
        // When
        let changed = sut.settle(going: ["goes"], ended: ["ended": .returned(at: .start), "other": .unknown])
        
        // Then
        #expect(changed.count == 1)
        #expect(changed[0].runs.map(\.result) == [nil, .ok, .unknown])
        #expect(changed[0].runs[2].endedAt == nil)
        #expect(sut.settle(going: ["goes"], ended: [:]).isEmpty)
    }
    
    @Test("a ticket with children stays until they are gone")
    func deleteAParent() throws {
        // Given
        var sut = Board.empty
        try sut.make("p")
        try sut.make("c2", parent: "p", at: 2)
        try sut.make("c1", parent: "P", at: 1)
        
        // When
        #expect(throws: Refusal.hasChildren("p", ["c1", "c2"])) { try sut.delete("p") }
        _ = try sut.delete("c1")
        _ = try sut.delete("c2")
        _ = try sut.delete("p")
        
        // Then
        #expect(sut.list(TicketFilter()).isEmpty)
    }
    
    @Test("the list holds what has all the filter writes, the last updated first")
    func list() throws {
        // Given
        var sut = Board.empty
        try sut.make("a", references: [Reference(address: "x")], at: 1)
        try sut.make("b", references: [Reference(address: "x")], parent: "a", at: 2)
        try sut.make("c", at: 3)
        _ = try sut.update(TicketChange(id: "a", status: .doing), by: .person, at: Date(timeIntervalSince1970: 4))
        
        // When
        let all = sut.list(TicketFilter())
        let referring = sut.list(TicketFilter(address: "x"))
        let both = sut.list(TicketFilter(status: .doing, address: "x"))
        let parts = sut.list(TicketFilter(parentJob: "A"))
        
        // Then
        #expect(all.map(\.id) == ["a", "c", "b"])
        #expect(referring.map(\.id) == ["a", "b"])
        #expect(both.map(\.id) == ["a"])
        #expect(parts.map(\.id) == ["b"])
    }
    
    // MARK: - Public
    // MARK: - Private
}
