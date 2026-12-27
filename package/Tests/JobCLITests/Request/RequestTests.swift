//
//  RequestTests.swift
//  JobCLITests
//
//  Created by JSilver on 12/28/26.
//

@testable import ForgeService
import Foundation
import Job
@testable import JobCLI
import Testing

@Suite("Request Tests")
struct RequestTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Lifecycle
    // MARK: - Test
    @Test("what a command sends is read as it was meant")
    func roundTrip() throws {
        // Given
        let id = try #require(TicketID("a"))
        let sut: [JobCLI.Request] = [
            .create(TicketDraft(
                id: id,
                title: "t",
                status: .todo,
                brief: "b",
                references: [Reference(address: "r", note: "n")],
                plan: [PlanItemDraft(id: 2, description: "d", status: .done), PlanItemDraft(description: "e")],
                parentJob: id
            )),
            .show(TicketReference(id: id)),
            .list(TicketFilter(status: .blocked, address: "r", parentJob: id)),
            .update(TicketChange(
                id: id,
                note: "n",
                brief: "b",
                reference: Reference(address: "r"),
                item: PlanItemChange(id: 1, description: "d", status: .dropped),
                status: .done
            )),
            .delete(TicketReference(id: id))
        ]
        
        for request in sut {
            // When
            let read = try Wire().value(JobCLI.Request.self, from: try Wire().data(from: request))
            
            // Then
            #expect(read == request)
        }
    }
    
    @Test("a payload that says it wrong does not read", arguments: [
        #"{"create": {"title": "t", "origin": {}}}"#,
        #"{"create": {"title": "t", "status": "backlog"}}"#,
        #"{"create": {"title": "t", "refs": [{"ref": "r", "why": "w"}]}}"#,
        #"{"create": {"title": "t", "plan": [{"id": 1}]}}"#,
        #"{"create": {"title": "t", "id": "../a"}}"#,
        #"{"create": {}}"#,
        #"{"update": {"id": "a", "item": {"desc": "d"}}}"#,
        #"{"update": {"id": "a", "ref_note": "n"}}"#,
        #"{"list": {}, "show": {"id": "a"}}"#,
        #"{"open": {}}"#
    ])
    func wrongPayload(payload: String) {
        // Given
        let data = Data(payload.utf8)
        
        // When
        let result = Result { try Wire().value(JobCLI.Request.self, from: data) }
        
        // Then
        #expect(throws: (any Error).self) { try result.get() }
    }
    
    // MARK: - Public
    // MARK: - Private
}
