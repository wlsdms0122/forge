//
//  ClaudeBackendArgumentsTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("ClaudeBackendArguments Tests")
struct ClaudeBackendArgumentsTests {
    // MARK: - Property
    private static let words = ["--tools", "Read,Bash", "--allowedTools", "Bash(git *)", "--anything", "a b"]
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("the first turn opens the session with session-id")
    func firstTurnUsesSessionID() throws {
        // Given
        let configuration = try configuration()
        
        // When
        let sut = arguments(configuration, session: ["--session-id", "UUID-1"])
        
        // Then
        #expect(adjacent(sut, "--session-id", "UUID-1"))
        #expect(!sut.contains("--resume"))
    }
    
    @Test("subsequent turns attach with resume")
    func resumeTurnUsesResume() throws {
        // Given
        let configuration = try configuration()
        
        // When
        let sut = arguments(configuration, session: ["--resume", "UUID-1"])
        
        // Then
        #expect(adjacent(sut, "--resume", "UUID-1"))
        #expect(!sut.contains("--session-id"))
    }
    
    @Test("a turn hands claude the permission's words as they are, a resumed one too", arguments: [
        ["--session-id", "UUID-1"],
        ["--resume", "UUID-1"]
    ])
    func permissionIsHandedOverAsItIs(session: [String]) throws {
        // Given
        let configuration = try configuration(permission: "review")
        
        // When
        let sut = arguments(configuration, session: session, extra: ["--verbose"])
        
        // Then
        #expect(adjacent(sut, "--model", "sonnet"))
        #expect(Array(sut.dropLast(2).suffix(7)) == Self.words + ["--verbose"])
    }
    
    @Test("without a permission claude is handed only what Forge writes itself, which no permission may hold")
    func forgeWritesOnlyItsOwnOptions() throws {
        // Given
        let configuration = try configuration(effort: "high")
        
        // When
        let first = arguments(configuration, session: ["--session-id", "S"], extra: ["--verbose", "--settings", "{}"])
        let later = arguments(configuration, session: ["--resume", "S"])
        let attached = arguments(configuration, user: nil, session: ["--resume", "S"])
        
        // Then
        let sut = Set((first + later + attached).filter { argument in argument.hasPrefix("-") })
        
        // `-p` is `--print`, spelled short.
        #expect(sut == ClaudeBackend.ownOptions.subtracting(["-p"]).union(["--verbose"]))
    }
    
    @Test("effort is handed as --effort, and left out emits none")
    func effortIsHandedAsOption() throws {
        // Given
        let withEffort = try configuration(effort: "high")
        let withoutEffort = try configuration()
        
        // When
        let specified = arguments(withEffort, session: [])
        let omitted = arguments(withoutEffort, session: [])
        
        // Then
        #expect(adjacent(specified, "--effort", "high"))
        #expect(!omitted.contains("--effort"))
    }
    
    @Test("output format flags are always attached, since parsing depends on them")
    func outputFormatAlwaysPresent() throws {
        // Given
        let configuration = try configuration()
        
        // When
        let sut = arguments(configuration, session: [])
        
        // Then
        #expect(adjacent(sut, "--output-format", "json"))
    }
    
    @Test("no session means no session flags")
    func noSessionWhenEmpty() throws {
        // Given
        let configuration = try configuration()
        
        // When
        let sut = arguments(configuration, session: [])
        
        // Then
        #expect(!sut.contains("--session-id"))
        #expect(!sut.contains("--resume"))
    }
    
    @Test("a prompt stands past every option, whatever it begins with", arguments: ["do work", "- one\n- two", "--model", "--"])
    func promptIsNoOption(prompt: String) throws {
        // Given
        let configuration = try configuration()
        
        // When
        let sut = arguments(configuration, user: prompt, session: [], extra: ["--verbose"])
        
        // Then
        #expect(sut.suffix(3) == ["--verbose", "--", prompt])
    }
    
    // MARK: - Public
    // MARK: - Private
    private func configuration(permission: String? = nil, effort: String? = nil) throws -> ClaudeAgentConfiguration {
        try ClaudeTranslator(permissions: PermissionTable(["review": Self.words], for: .claude))
            .translate(Agent(model: "claude:sonnet", effort: effort, permission: permission))
    }
    
    private func arguments(
        _ configuration: ClaudeAgentConfiguration,
        user: String? = "do work",
        session: [String],
        extra: [String] = []
    ) -> [String] {
        ClaudeBackend.buildArguments(
            configuration: configuration,
            user: user,
            outputFormat: "json",
            session: session,
            extra: extra
        )
    }
    
    private func adjacent(_ arguments: [String], _ flag: String, _ value: String) -> Bool {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return false }
        
        return arguments[index + 1] == value
    }
}
