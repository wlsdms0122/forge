//
//  RequestTests.swift
//  InboxCLITests
//
//  Created by JSilver on 12/25/26.
//

import ForgeService
import Foundation
import Inbox
@testable import InboxCLI
import Testing

@Suite("Request Tests")
struct RequestTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("each of the five payloads reads", arguments: [
        (
            #"{"ask": {"title": "Name?", "choices": []}}"#,
            Request.ask(AskRequest(title: "Name?", choices: []))
        ),
        (
            #"{"ask":{"title":"R","body":"b","choices":[{"id":"a","title":"A"}],"group":"g","subject":"s"}}"#,
            .ask(AskRequest(
                title: "R",
                body: "b",
                choices: [Choice(id: "a", title: "A")],
                group: "g",
                subject: "s"
            ))
        ),
        (
            #"{"ask": {"title": "R", "choices": [], "body": null, "group": null, "subject": null}}"#,
            .ask(AskRequest(title: "R", choices: []))
        ),
        (#"{"list": {}}"#, .list),
        (#"{"wait": {"revision": 3}}"#, .wait(WaitRequest(revision: 3))),
        (
            #"{"answer": {"id": "q", "choice": "a", "text": "t", "remember": true}}"#,
            .answer(AnswerRequest(id: "q", answer: Answer(choice: "a", text: "t"), remember: true))
        ),
        (#"{"answer": {"id": "q", "text": "t"}}"#, .answer(AnswerRequest(id: "q", answer: Answer(text: "t")))),
        (#"{"forget": {"group": "g"}}"#, .forget(ForgetRequest(group: "g"))),
        (#"{"forget": {"group": "g", "subject": "s"}}"#, .forget(ForgetRequest(group: "g", subject: "s")))
    ])
    func payloadReads(text: String, expected: Request) throws {
        // Given
        let data = Data(text.utf8)
        
        // When
        let sut = try JSONDecoder().decode(Request.self, from: data)
        
        // Then
        #expect(sut == expected)
    }
    
    @Test("a payload that is none of the five, or two, or holds a key it does not know is refused", arguments: [
        #"{}"#,
        #"{"list": {}, "wait": {"revision": 1}}"#,
        #"{"delete": {}}"#,
        #"{"list": {"all": true}}"#,
        #"{"answer": {"id": "q", "choice": "a", "remeber": true}}"#,
        #"{"ask": {"title": "Run?", "choices": [{"id": "a", "title": "A", "note": "n"}]}}"#
    ])
    func unknownPayloadIsRefused(text: String) {
        // Given
        let data = Data(text.utf8)
        
        // When
        let sut = Result { try JSONDecoder().decode(Request.self, from: data) }
        
        // Then
        #expect(throws: MalformedPayload.self) { try sut.get() }
    }
    
    @Test("a question whose title is not one line, or whose choices share an id, is refused", arguments: [
        #"{"ask": {"title": "", "choices": []}}"#,
        #"{"ask": {"title": "a\nb", "choices": []}}"#,
        #"{"ask": {"title": "Run?", "choices": [{"id": "a", "title": "A"}, {"id": "a", "title": "B"}]}}"#
    ])
    func unfitQuestionIsRefused(text: String) {
        // Given
        let data = Data(text.utf8)
        
        // When
        let sut = Result { try JSONDecoder().decode(Request.self, from: data) }
        
        // Then
        #expect(throws: MalformedPayload.self) { try sut.get() }
    }
    
    @Test("a payload without a parameter it needs does not read", arguments: [
        #"{"ask": {"title": "Run?"}}"#,
        #"{"ask": {"choices": []}}"#,
        #"{"wait": {}}"#,
        #"{"answer": {"choice": "a"}}"#,
        #"{"forget": {}}"#
    ])
    func missingParameterDoesNotRead(text: String) {
        // Given
        let data = Data(text.utf8)
        
        // When
        let sut = Result { try JSONDecoder().decode(Request.self, from: data) }
        
        // Then
        #expect(throws: DecodingError.self) { try sut.get() }
    }
    
    // MARK: - Public
    // MARK: - Private
}
