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
    private let translator = CodexTranslator()
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("with permission unspecified, codex's own settings are untouched")
    func nilPermissionPreservesNativeConfiguration() throws {
        // Given
        let agent = try Agent(model: "codex", workingDirectory: "/work")
        
        // When
        let native = try translator.translate(agent).value
        
        // Then
        #expect(native.model == nil)
        #expect(native.workingDirectory == "/work")
        #expect(!native.permissionArguments.contains { argument in argument.contains("sandbox_mode") })
        #expect(!native.permissionArguments.contains("--dangerously-bypass-approvals-and-sandbox"))
    }
    
    @Test("safe permission maps to the codex vocabulary")
    func safePermissionMapsToCodexTerms() throws {
        // Given
        let agent = try Agent(model: "codex:gpt-x", permissionMode: .safe)
        
        // When
        let native = try translator.translate(agent).value
        
        // Then
        #expect(native.model == "gpt-x")
        #expect(native.permissionArguments.contains("sandbox_mode=\"workspace-write\""))
        #expect(native.permissionArguments.contains("approval_policy=\"never\""))
        #expect(native.configurationArguments.contains(
            "shell_environment_policy.ignore_default_excludes=true"))
        #expect(!native.configurationArguments.contains("web_search=\"disabled\""))
        #expect(!native.configurationArguments.contains("agents.enabled=false"))
    }
    
    @Test("a list that leaves out a tool codex cannot hide is refused outside bypass", arguments: [
        ([], "it cannot hide command, files.read, files.write, mcp."),
        ([.web, .delegate], "it cannot hide command, files.read, files.write, mcp."),
        ([.filesRead, .filesWrite, .modelContextProtocol("*")], "it cannot hide command.")
    ] as [(allowed: [AgentTool], said: String)], [nil, .safe, .restrict] as [PermissionMode?])
    func listWithoutAToolCodexCannotHideIsRefused(
        refused: (allowed: [AgentTool], said: String),
        permissionMode: PermissionMode?
    ) throws {
        // Given
        let agent = try Agent(model: "codex", allowed: refused.allowed, permissionMode: permissionMode)
        
        // When
        let error = try #require(throws: AgentValidationError.self) { try translator.translate(agent) }
        
        // Then
        #expect(error.message.contains(refused.said), "\(error.message)")
        #expect(error.message.contains("permission_mode"), "\(error.message)")
    }
    
    @Test("a list without a command is refused under bypass, for the command alone", arguments: [
        [],
        [.web, .delegate],
        [.filesRead, .filesWrite, .modelContextProtocol("*")]
    ] as [[AgentTool]])
    func listWithoutACommandIsRefusedUnderBypass(allowed: [AgentTool]) throws {
        // Given
        let agent = try Agent(model: "codex", allowed: allowed, permissionMode: .bypass)
        
        // When
        let error = try #require(throws: AgentValidationError.self) { try translator.translate(agent) }
        
        // Then
        #expect(error.message.contains("it cannot hide command."), "\(error.message)")
    }
    
    @Test("a command pattern is refused where codex would run every command", arguments: [
        nil, .safe, .restrict
    ] as [PermissionMode?])
    func commandPatternIsRefusedOutsideBypass(permissionMode: PermissionMode?) throws {
        // Given
        let agent = try Agent(
            model: "codex",
            allowed: try everything(command: ["git", "*"]),
            permissionMode: permissionMode
        )
        
        // When
        let error = try #require(throws: AgentValidationError.self) { try translator.translate(agent) }
        
        // Then
        #expect(error.message.contains("it cannot narrow command:git *."), "\(error.message)")
    }
    
    @Test("under bypass a command pattern narrows nothing, and the list hides web and delegate alone")
    func bypassTakesAListOfAllCodexCannotHide() throws {
        // Given
        let agent = try Agent(
            model: "codex",
            allowed: try everything(command: ["git", "*"]),
            permissionMode: .bypass
        )
        
        // When
        let translated = try translator.translate(agent)
        
        // Then
        #expect(translated.value.permissionArguments == ["--dangerously-bypass-approvals-and-sandbox"])
        #expect(translated.value.configurationArguments.contains("web_search=\"disabled\""))
        #expect(translated.value.configurationArguments.contains("agents.enabled=false"))
        #expect(translated.value.configurationArguments.contains("features.multi_agent_v2=false"))
        #expect(translated.diagnostics.isEmpty)
    }
    
    @Test("under bypass a list with a command runs, and what codex keeps beyond it is told of", arguments: [
        ([], ["files.read", "files.write", "mcp:*"]),
        ([.filesRead, .web], ["files.write", "mcp:*"]),
        ([.filesRead, .filesWrite, .modelContextProtocol("github.*")], ["mcp:*"])
    ] as [(listed: [AgentTool], left: [String])])
    func bypassTellsOfToolsLeftOutOfAList(list: (listed: [AgentTool], left: [String])) throws {
        // Given
        let agent = try Agent(
            model: "codex",
            allowed: [.command(try commandPattern(["git", "*"]))] + list.listed,
            permissionMode: .bypass
        )
        
        // When
        let translated = try translator.translate(agent)
        
        // Then
        #expect(translated.value.permissionArguments == ["--dangerously-bypass-approvals-and-sandbox"])
        #expect(translated.diagnostics.allSatisfy { diagnostic in diagnostic.field == "tools.allowed" })
        #expect(translated.diagnostics.map(\.message) == list.left.map { tool in
            "\(tool) is not in the list, and codex exec cannot hide it; it was left available"
        })
    }
    
    @Test("a list with web and delegate leaves both on")
    func listedWebAndDelegateStayOn() throws {
        // Given
        let agent = try Agent(
            model: "codex",
            allowed: try everything(command: ["git", "*"]) + [.web, .delegate],
            permissionMode: .bypass
        )
        
        // When
        let native = try translator.translate(agent).value
        
        // Then
        #expect(!native.configurationArguments.contains("web_search=\"disabled\""))
        #expect(!native.configurationArguments.contains("agents.enabled=false"))
    }
    
    @Test("a listed tool codex does not have is told of")
    func listedScheduleIsToldOf() throws {
        // Given
        let agent = try Agent(
            model: "codex",
            allowed: try everything(command: ["git", "*"]) + [.schedule],
            permissionMode: .bypass
        )
        
        // When
        let diagnostics = try translator.translate(agent).diagnostics
        
        // Then
        #expect(diagnostics.map(\.field) == ["tools.allowed"])
        #expect(diagnostics.allSatisfy { diagnostic in diagnostic.message.contains("schedule") })
    }
    
    @Test("an mcp pattern is refused outside bypass")
    func mcpPatternIsRefusedOutsideBypass() throws {
        // Given
        let agent = try Agent(
            model: "codex",
            allowed: [
                .filesRead,
                .filesWrite,
                .command(try commandPattern(["git", "*"])),
                .modelContextProtocol("github.*")
            ]
        )
        
        // When
        let error = try #require(throws: AgentValidationError.self) { try translator.translate(agent) }
        
        // Then
        #expect(error.message.contains("it cannot narrow command:git *, mcp:github.*."), "\(error.message)")
    }
    
    @Test("bypass goes through the codex native flag")
    func bypassMapsToCodexNativeFlag() throws {
        // Given
        let agent = try Agent(model: "codex", permissionMode: .bypass)
        
        // When
        let native = try translator.translate(agent).value
        
        // Then
        #expect(native.permissionArguments.contains("--dangerously-bypass-approvals-and-sandbox"))
    }
    
    @Test("no forge tool gate is carried in the arguments")
    func agentArgumentsCarryNoForgeToolGate() throws {
        // Given
        let agent = try Agent(
            model: "codex",
            allowed: try everything(command: ["forge", "*"]),
            permissionMode: .bypass
        )
        
        // When
        let arguments = translator.agentArguments(
            configuration: try translator.translate(agent).value)
        
        // Then
        #expect(!arguments.contains("--enable"))
        #expect(!arguments.contains("--dangerously-bypass-hook-trust"))
        #expect(!arguments.contains { argument in argument.hasPrefix("hooks.") })
        #expect(!arguments.contains { argument in argument.contains("_codex-authorize-tool") })
    }
    
    @Test("both initial and resume arguments use codex native forms")
    func initialAndResumeArgumentsUseNativeCodexShape() throws {
        // Given
        let native = try translator.translate(Agent(model: "codex:gpt-x")).value
        
        // When
        let initial = CodexBackend.arguments(
            agentArguments: translator.agentArguments(configuration: native),
            resume: nil)
        let resumed = CodexBackend.arguments(
            agentArguments: translator.agentArguments(configuration: native),
            resume: "thread-1")
        
        // Then
        #expect(initial.prefix(2) == ["exec", "--json"])
        #expect(!initial.contains("resume"))
        #expect(adjacent(initial, "--model", "gpt-x"))
        #expect(initial.last == "-")
        #expect(resumed.prefix(3) == ["exec", "resume", "--json"])
        #expect(Array(resumed.suffix(2)) == ["thread-1", "-"])
    }
    
    @Test("restrict without an approval channel runs the shell in a read-only sandbox, and says so")
    func restrictWithoutApprovalChannelRunsReadOnly() throws {
        // Given
        let agent = try Agent(model: "codex", permissionMode: .restrict)
        
        // When
        let translated = try translator.translate(agent)
        
        // Then
        #expect(translated.value.permissionArguments.contains("sandbox_mode=\"read-only\""))
        #expect(translated.value.configurationArguments.contains("web_search=\"disabled\""))
        #expect(translated.value.configurationArguments.contains("agents.enabled=false"))
        #expect(translated.value.configurationArguments.contains("features.multi_agent_v2=false"))
        #expect(translated.diagnostics.map(\.field) == ["permission"])
        #expect(translated.diagnostics.allSatisfy { diagnostic in
            diagnostic.message.contains("read-only sandbox") && !diagnostic.message.contains("tool-less")
        })
    }
    
    // MARK: - Public
    // MARK: - Private
    /// All codex cannot hide, with commands held to one pattern.
    private func everything(command tokens: [String]) throws -> [AgentTool] {
        [.filesRead, .filesWrite, .command(try commandPattern(tokens)), .modelContextProtocol("*")]
    }
    
    private func adjacent(_ arguments: [String], _ flag: String, _ value: String) -> Bool {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return false }
        
        return arguments[index + 1] == value
    }
}
