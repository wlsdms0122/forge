//
//  RequestTests.swift
//  MailboxCLITests
//
//  Created by JSilver on 12/26/26.
//

import ForgeService
import Foundation
@testable import MailboxCLI
import Testing

@Suite("Request Tests")
struct RequestTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("each of the three payloads reads", arguments: [
        (#"{"send": {"to": "a", "text": "t"}}"#, Request.send(SendRequest(to: "a", text: "t"))),
        (#"{"send": {"to": "a", "text": "t", "name": null}}"#, .send(SendRequest(to: "a", text: "t"))),
        (#"{"send": {"to": "a", "text": "t", "name": "n"}}"#, .send(SendRequest(to: "a", text: "t", name: "n"))),
        (#"{"take": {"name": "a"}}"#, .take(TakeRequest(name: "a"))),
        (#"{"list": {}}"#, .list)
    ])
    func payloadReads(text: String, expected: Request) throws {
        // Given
        let data = Data(text.utf8)
        
        // When
        let sut = try JSONDecoder().decode(Request.self, from: data)
        
        // Then
        #expect(sut == expected)
    }
    
    @Test("a payload that is none of the three, or two, or holds a key it does not know is refused", arguments: [
        #"{}"#,
        #"{"list": {}, "take": {"name": "a"}}"#,
        #"{"delete": {}}"#,
        #"{"list": {"all": true}}"#,
        #"{"take": {"name": "a", "limit": 1}}"#,
        #"{"send": {"to": "a", "text": "t", "from": "the owner"}}"#
    ])
    func unknownPayloadIsRefused(text: String) {
        // Given
        let data = Data(text.utf8)
        
        // When
        let sut = Result { try JSONDecoder().decode(Request.self, from: data) }
        
        // Then
        #expect(throws: MalformedPayload.self) { try sut.get() }
    }
    
    // MARK: - Public
    // MARK: - Private
}
