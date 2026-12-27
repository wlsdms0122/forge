//
//  TicketIDTests.swift
//  JobTests
//
//  Created by JSilver on 12/28/26.
//

@testable import Job
import Testing

@Suite("TicketID Tests")
struct TicketIDTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Lifecycle
    // MARK: - Test
    @Test("an id is plain letters of a length, and does not begin with a dot", arguments: [
        ("a", true),
        ("A.b_c-9", true),
        (String(repeating: "a", count: 250), true),
        (String(repeating: "a", count: 251), false),
        ("", false),
        (".a", false),
        ("a/b", false),
        ("a b", false),
        ("é", false)
    ])
    func form(text: String, isID: Bool) {
        // Given
        // When
        let sut = TicketID(text)
        
        // Then
        #expect((sut != nil) == isID)
    }
    
    @Test("two ids that differ in the case of letters are one")
    func caseDoesNotCount() {
        // Given
        let other: TicketID = "J-A1"
        
        // When
        let sut: TicketID = "j-a1"
        
        // Then
        #expect(sut == other)
        #expect(Set([sut, other]).count == 1)
    }
    
    @Test("a random id has the form")
    func randomHasTheForm() {
        // Given
        // When
        let sut = TicketID.random()
        
        // Then
        #expect(TicketID(sut.description) != nil)
        #expect(sut.description.count == 10)
    }
    
    // MARK: - Public
    // MARK: - Private
}
