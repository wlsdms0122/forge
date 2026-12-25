//
//  WorkflowDescribeTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("WorkflowDescribe Tests")
struct WorkflowDescribeTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("describe")

    // MARK: - Initializer
    // MARK: - Test
    @Test("Returns the declared inputs and the return type")
    func returnsInputsAndOutputsSchema() async throws {
        // Given
        let (method, authority, directory) = try await makeMethod("schema")
        defer { try? FileManager.default.removeItem(at: directory) }
        try workflowFile(#"""
        parameters: [ msg: String, tag: String? ]
        failing: [nonzero_exit, timeout]
        body:
          - let: x
            value: { call: { procedure: shell, arguments: { command: ["/bin/echo", { ref: msg }] } } }
        returns: "Dictionary<String, Any>"
        result: { dictionary: [ [v, { ref: x }] ] }
        """#).write(to: directory.appendingPathComponent("echo.yaml"),
            atomically: true, encoding: .utf8)
        let token = authority.mint(TokenClaims(principal: "system:admin"))

        // When
        let result = try await method.handle(request(["token": .string(token), "path": "echo.yaml"]))

        // Then
        #expect(result["path"]?.stringValue == "echo.yaml")
        let inputs = result["inputs"]?.objectValue ?? [:]
        let message = inputs["msg"]?.objectValue ?? [:]
        #expect(message["type"]?.stringValue == "String")
        let tag = inputs["tag"]?.objectValue ?? [:]
        #expect(tag["type"]?.stringValue == "String?")
        #expect(result["returns"]?.stringValue == "Dictionary<String, Any>")
    }
    
    @Test("Describe answers the description and each input's hint the file writes beside them")
    func answersTheProseBesideTheDeclaration() async throws {
        // Given
        let (method, authority, directory) = try await makeMethod("prose")
        defer { try? FileManager.default.removeItem(at: directory) }
        try workflowFile(#"""
        description: Says hello.
        parameters: [ who: { type: String, hint: whom to greet }, loud: { type: Bool, default: false } ]
        returns: String
        result: { format: "hello, ${who}", with: { who: { ref: who } } }
        """#).write(to: directory.appendingPathComponent("greet.yaml"),
            atomically: true, encoding: .utf8)
        let token = authority.mint(TokenClaims(principal: "system:admin"))

        // When
        let described = try await method.handle(request(["token": .string(token), "path": "greet.yaml"]))

        // Then
        #expect(described["description"]?.stringValue == "Says hello.")
        let inputs = described["inputs"]?.objectValue ?? [:]
        #expect((inputs["who"]?.objectValue)?["hint"]?.stringValue == "whom to greet")
        #expect((inputs["loud"]?.objectValue)?["hint"] == nil)
        #expect((inputs["loud"]?.objectValue)?["type"]?.stringValue == "Bool?", "a default makes an input one a caller may leave out")
    }

    @Test("A workflow with no parameters answers empty inputs and returns Null")
    func emptyInputsAndOutputsAreEmptyObjects() async throws {
        // Given
        let (method, authority, directory) = try await makeMethod("empty")
        defer { try? FileManager.default.removeItem(at: directory) }
        try workflowFile(#"""
        failing: [nonzero_exit, timeout]
        body:
          - let: x
            value: { call: { procedure: shell, arguments: { command: ["/bin/true"] } } }
        """#).write(to: directory.appendingPathComponent("noop.yaml"),
            atomically: true, encoding: .utf8)
        let token = authority.mint(TokenClaims(principal: "system:admin"))

        // When
        let result = try await method.handle(request(["token": .string(token), "path": "noop.yaml"]))

        // Then
        #expect((result["inputs"]?.objectValue)?.isEmpty == true)
        #expect(result["returns"]?.stringValue == "Null")
    }
    
    @Test("Throws when the path parameter is missing")
    func missingPathParamThrows() async throws {
        // Given
        let (method, authority, directory) = try await makeMethod("missing-path")
        defer { try? FileManager.default.removeItem(at: directory) }
        let token = authority.mint(TokenClaims(principal: "system:admin"))
        do {

            // When
            _ = try await method.handle(request(["token": .string(token)]))

            // Then
            Issue.record("expected ProtocolError")
        } catch let error as ProtocolError {
            #expect(error.message.contains("path"), Comment(rawValue: error.message))
        }
    }
    
    @Test("Throws for an unknown workflow")
    func unknownWorkflowThrows() async throws {
        // Given
        let (method, authority, directory) = try await makeMethod("unknown")
        defer { try? FileManager.default.removeItem(at: directory) }
        let token = authority.mint(TokenClaims(principal: "system:admin"))
        do {

            // When
            _ = try await method.handle(request(["token": .string(token), "path": "nope.yaml"]))

            // Then
            Issue.record("expected WorkflowNotFound")
        } catch let error as WorkflowNotFound {
            #expect(error.message.contains("nope"), Comment(rawValue: error.message))
        }
    }
    
    @Test("Names a broken workflow as broken, the way dispatch does")
    func brokenWorkflowThrowsValidationError() async throws {
        // Given
        let (method, authority, directory) = try await makeMethod("broken")
        defer { try? FileManager.default.removeItem(at: directory) }
        try "body: [".write(
            to: directory.appendingPathComponent("broken.yaml"),
            atomically: true,
            encoding: .utf8
        )
        let token = authority.mint(TokenClaims(principal: "system:admin"))
        do {

            // When
            _ = try await method.handle(request(["token": .string(token), "path": "broken.yaml"]))

            // Then
            Issue.record("expected WorkflowValidationError")
        } catch let error as WorkflowValidationError {
            #expect(error.message.contains("broken"), Comment(rawValue: error.message))
        }
    }
    
    // MARK: - Private
    
    private func makeMethod(_ test: String) async throws
    
    -> (WorkflowDescribeMethod, TokenAuthority, URL) {
        let directory = try temporary.make(test)
        let reader = try WorkflowReader(directory: directory)
        let authority = TokenAuthority()
        
        return (WorkflowDescribeMethod(workflows: reader), authority, directory)
    }
    
    private func request(_ params: [String: JSONValue]) -> RPCRequest {
        RPCRequest(id: "r-\(UUID().uuidString.prefix(6))",
            method: "workflow.describe", params: params)
    }
}
