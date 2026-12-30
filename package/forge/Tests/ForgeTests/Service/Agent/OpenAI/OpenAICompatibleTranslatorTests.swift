//
//  OpenAICompatibleTranslatorTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("OpenAICompatibleTranslator Tests")
struct OpenAICompatibleTranslatorTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("a permission's patterns are the commands the agent's one tool runs")
    func permissionIsTheCommandsOfTheTool() throws {
        // Given
        let sut = try Self.translator(["review": ["git pull"]])
        
        // When
        let native = try sut.translate(Agent(model: "local:m", permission: "review"))
        
        // Then
        #expect(native.tools.map(\.name) == ["run_command"])
        #expect(native.tools.first?.parametersJSON.contains("\"argv\"") == true)
        #expect(native.commandAuthorization.authorize(argv: ["git", "pull"]) == .allowed(argv: ["git", "pull"]))
        #expect(
            native.commandAuthorization.authorize(argv: ["git", "pull", "origin"])
                == .denied(reason: "the agent's permission does not let it run")
        )
    }
    
    @Test("a permission of no command shows no tool, and one of every command runs any")
    func permissionsOfNoneAndOfEveryCommand() throws {
        // Given
        let sut = try Self.translator(["none": [], "every": ["*"]])
        
        // When
        let none = try sut.translate(Agent(model: "local:m", permission: "none"))
        let every = try sut.translate(Agent(model: "local:m", permission: "every"))
        
        // Then
        #expect(none.tools.isEmpty)
        #expect(every.tools.map(\.name) == ["run_command"])
        #expect(every.commandAuthorization.authorize(argv: ["ls", "-l"]) == .allowed(argv: ["ls", "-l"]))
    }
    
    @Test("an agent without a permission runs no command")
    func noPermissionRunsNoCommand() throws {
        // Given
        let sut = try Self.translator(["every": ["*"]])
        
        // When
        let native = try sut.translate(Agent(model: "local:m"))
        
        // Then
        #expect(native.tools.isEmpty)
        #expect(native.commandAuthorization.isEmpty)
    }
    
    @Test("a model left out is left to the endpoint")
    func modelLeftOutIsLeftToTheEndpoint() throws {
        // Given
        let sut = OpenAICompatibleTranslator()
        
        // When
        let named = try sut.translate(Agent(model: "local:llama3"))
        let leftOut = try sut.translate(Agent(model: "local"))
        
        // Then
        #expect(named.model == "llama3")
        #expect(leftOut.model == nil)
    }
    
    // MARK: - Public
    // MARK: - Private
    private static func translator(_ patterns: [String: [String]]) throws -> OpenAICompatibleTranslator {
        OpenAICompatibleTranslator(
            permissions: PermissionTable(
                try patterns.mapValues(CommandAuthorizationPolicy.init(patterns:)),
                for: .openAICompatible
            )
        )
    }
}
