//
//  CodexTranslatorTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("CodexTranslator Tests")
struct CodexTranslatorTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("with permission unspecified, codex's own settings are untouched")
    func nilPermissionPreservesNativeConfiguration() throws {
        // Given
        let sut = CodexTranslator()
        
        // When
        let native = try sut.translate(Agent(model: "codex", workingDirectory: "/work"))
        
        // Then
        #expect(native.model == nil)
        #expect(native.workingDirectory == "/work")
        #expect(native.permissionArguments.isEmpty)
    }
    
    @Test("a permission's words are handed to codex as they are, before what Forge writes")
    func permissionIsHandedOverAsItIs() throws {
        // Given
        let words = ["-c", "sandbox_mode=\"read-only\"", "--anything", "a b"]
        let sut = CodexTranslator(permissions: PermissionTable(["review": words], for: .codex))
        
        // When
        let native = try sut.translate(Agent(model: "codex:gpt-x", permission: "review"))
        let arguments = sut.agentArguments(configuration: native)
        
        // Then
        #expect(Array(arguments.prefix(6)) == ["--model", "gpt-x"] + words)
        #expect(native.configurationArguments.contains("shell_environment_policy.ignore_default_excludes=true"))
    }
    
    @Test("without a permission codex is handed only what Forge writes itself, which no permission may hold")
    func forgeWritesOnlyItsOwnOptions() throws {
        // Given
        let sut = CodexTranslator()
        
        // When
        let arguments = CodexBackend.arguments(
            agentArguments: sut.agentArguments(
                configuration: try sut.translate(Agent(model: "codex:gpt-x", effort: "high"))
            ),
            resume: nil
        )
        
        // Then
        let written = arguments.filter { argument in argument.hasPrefix("--") || argument.contains("=") }
        
        #expect(written.filter { argument in CodexBackend.ownOption(argument) == nil } == ["--skip-git-repo-check"])
    }
    
    @Test("effort is handed as model_reasoning_effort, and left out emits none")
    func effortIsHandedAsConfigOverride() throws {
        // Given
        let sut = CodexTranslator()
        
        // When
        let specified = sut.agentArguments(
            configuration: try sut.translate(Agent(model: "codex:gpt-x", effort: "high"))
        )
        let omitted = sut.agentArguments(configuration: try sut.translate(Agent(model: "codex:gpt-x")))
        
        // Then
        #expect(adjacent(specified, "-c", "model_reasoning_effort=\"high\""))
        #expect(!omitted.contains { argument in argument.hasPrefix("model_reasoning_effort=") })
    }
    
    @Test("both initial and resume arguments use codex native forms")
    func initialAndResumeArgumentsUseNativeCodexShape() throws {
        // Given
        let sut = CodexTranslator()
        let native = try sut.translate(Agent(model: "codex:gpt-x"))
        
        // When
        let initial = CodexBackend.arguments(
            agentArguments: sut.agentArguments(configuration: native),
            resume: nil
        )
        let resumed = CodexBackend.arguments(
            agentArguments: sut.agentArguments(configuration: native),
            resume: "thread-1"
        )
        
        // Then
        #expect(initial.prefix(2) == ["exec", "--json"])
        #expect(!initial.contains("resume"))
        #expect(adjacent(initial, "--model", "gpt-x"))
        #expect(initial.last == "-")
        #expect(resumed.prefix(3) == ["exec", "resume", "--json"])
        #expect(Array(resumed.suffix(2)) == ["thread-1", "-"])
    }
    
    // MARK: - Public
    // MARK: - Private
    private func adjacent(_ arguments: [String], _ flag: String, _ value: String) -> Bool {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return false }
        
        return arguments[index + 1] == value
    }
}
