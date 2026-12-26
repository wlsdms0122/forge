//
//  PermissionConfigTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("PermissionConfig Tests")
struct PermissionConfigTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("permission")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("with no config the names read, write and full are there, each with words for every kind")
    func shippedNamesStandWithoutAConfig() throws {
        // Given
        
        // When
        let sut = try permissions("")
        
        // Then
        #expect(sut.map(\.name) == ["full", "read", "write"])
        #expect(sut.allSatisfy { permission in Set(permission.words.keys) == Set(BackendKind.allCases) })
    }
    
    @Test("read shows claude its three reading tools, allowed, and asks nothing past them")
    func readOnClaude() throws {
        // Given
        
        // When
        let sut = try #require(try permission("read", in: "").words[.claudeCLI])
        
        // Then
        #expect(
            sut == [
                "--tools", "Read,Glob,Grep",
                "--allowedTools", "Read,Glob,Grep",
                "--permission-mode", "dontAsk"
            ]
        )
    }
    
    @Test("write shows claude the editing tools too, and leaves which edits pass to acceptEdits")
    func writeOnClaude() throws {
        // Given
        
        // When
        let sut = try #require(try permission("write", in: "").words[.claudeCLI])
        
        // Then
        #expect(
            sut == [
                "--tools", "Read,Glob,Grep,Edit,Write,NotebookEdit",
                "--allowedTools", "Read,Glob,Grep",
                "--permission-mode", "acceptEdits"
            ]
        )
    }
    
    @Test("read holds codex to a read-only sandbox with web search and subagents off, and write to its workspace")
    func readAndWriteOnCodex() throws {
        // Given
        
        // When
        let read = try #require(try permission("read", in: "").words[.codexCLI])
        let write = try #require(try permission("write", in: "").words[.codexCLI])
        
        // Then
        #expect(
            read == [
                "-c", "sandbox_mode=\"read-only\"",
                "-c", "approval_policy=\"never\"",
                "-c", "web_search=\"disabled\"",
                "-c", "agents.enabled=false",
                "-c", "features.multi_agent_v2=false"
            ]
        )
        #expect(write == ["-c", "sandbox_mode=\"workspace-write\"", "-c", "approval_policy=\"never\""])
    }
    
    @Test("full holds nothing back on any kind")
    func fullHoldsNothingBack() throws {
        // Given
        
        // When
        let sut = try permission("full", in: "")
        
        // Then
        #expect(sut.words[.claudeCLI] == ["--permission-mode", "bypassPermissions"])
        #expect(sut.words[.codexCLI] == ["--dangerously-bypass-approvals-and-sandbox"])
        #expect(sut.commandAuthorization?.authorize(argv: ["rm", "x"]) == .allowed(argv: ["rm", "x"]))
    }
    
    @Test("read and write leave an openai-compatible agent no command", arguments: ["read", "write"])
    func readAndWriteRunNoCommand(name: String) throws {
        // Given
        
        // When
        let sut = try permission(name, in: "")
        
        // Then
        #expect(sut.commandAuthorization?.isEmpty == true)
    }
    
    @Test("a name the file writes stands beside the shipped ones, and says nothing for a kind it leaves out")
    func writtenNameStandsBesideTheShipped() throws {
        // Given
        let toml = """
        [permission.review]
        claude-cli = ["--tools", "Read,Bash", "--allowedTools", "Bash(git *)"]
        openai-compat = ["git *", "ls"]
        """
        
        // When
        let sut = try permission("review", in: toml)
        
        // Then
        #expect(try permissions(toml).map(\.name) == ["full", "read", "review", "write"])
        #expect(sut.words[.claudeCLI] == ["--tools", "Read,Bash", "--allowedTools", "Bash(git *)"])
        #expect(sut.words[.codexCLI] == nil)
        #expect(sut.commandAuthorization?.authorize(argv: ["git", "log", "-1"]) == .allowed(argv: ["git", "log", "-1"]))
        #expect(sut.commandAuthorization?.authorize(argv: ["ls", "-l"]) != .allowed(argv: ["ls", "-l"]))
    }
    
    @Test("a kind written under a shipped name replaces that kind alone")
    func writtenKindReplacesThatKindAlone() throws {
        // Given
        let shipped = try permission("read", in: "")
        
        // When
        let sut = try permission("read", in: "[permission.read]\nopenai-compat = [\"cat *\"]")
        
        // Then
        #expect(sut.words[.openAICompatible] == ["cat *"])
        #expect(sut.words[.claudeCLI] == shipped.words[.claudeCLI])
        #expect(sut.words[.codexCLI] == shipped.words[.codexCLI])
    }
    
    @Test("an option Forge writes itself is refused, naming the permission, the kind and the option", arguments: [
        ("claude-cli", "-p"),
        ("claude-cli", "--print"),
        ("claude-cli", "--"),
        ("claude-cli", "--model"),
        ("claude-cli", "--input-format"),
        ("claude-cli", "--output-format"),
        ("claude-cli", "--session-id"),
        ("claude-cli", "--resume"),
        ("claude-cli", "--settings"),
        ("codex-cli", "--model"),
        ("codex-cli", "--json"),
        ("codex-cli", "--image"),
        ("codex-cli", "-i"),
        ("codex-cli", "hooks.state"),
        ("codex-cli", "hooks"),
        ("codex-cli", "shell_environment_policy.inherit")
    ])
    func ownOptionIsRefused(kind: String, option: String) throws {
        // Given
        let written = option.hasPrefix("-") ? option : "\(option)=1"
        
        // When
        let refusal = #expect(throws: ConfigError.self) {
            try permissions("[permission.review]\n\(kind) = [\"--fine\", \"\(written)\", \"x\"]")
        }
        
        // Then
        #expect(refusal?.message == "config [permission.review]: '\(kind)' holds \(option), which Forge writes itself")
    }
    
    @Test("a word that only looks like one of Forge's options is the backend's to read")
    func otherWordsAreHandedOver() throws {
        // Given
        let toml = """
        [permission.review]
        claude-cli = ["--append-system-prompt", "hooks.x=1"]
        codex-cli = ["--enable", "hooks", "-c", "tools.hooks=1"]
        """
        
        // When
        
        // Then
        #expect(throws: Never.self) { try permissions(toml) }
    }
    
    @Test("a command pattern that does not parse is refused, with every command among others such a one", arguments: [
        ("[\"*\", \"git *\"]", "command pattern must start with an executable"),
        ("[\"git * push\"]", "command pattern takes '*' only as its last word"),
        ("[\"git 'x\"]", "command pattern has an unbalanced quote or escape")
    ])
    func brokenPatternIsRefused(patterns: String, reason: String) throws {
        // Given
        
        // When
        let refusal = #expect(throws: ConfigError.self) {
            try permissions("[permission.review]\nopenai-compat = \(patterns)")
        }
        
        // Then
        #expect(refusal?.message == "config [permission.review]: 'openai-compat': \(reason)")
    }
    
    @Test("a kind no backend is of, and a value that is no array of strings, are refused", arguments: [
        (
            "claude = [\"x\"]",
            "config [permission.review]: unknown key 'claude'; known keys: claude-cli, codex-cli, openai-compat"
        ),
        ("claude-cli = \"--tools\"", "config [permission.review]: 'claude-cli' must be array, given string"),
        ("codex-cli = [1]", "config [permission.review]: 'codex-cli' must be an array of strings")
    ])
    func mistypedPermissionIsRefused(line: String, message: String) throws {
        // Given
        
        // When
        let refusal = #expect(throws: ConfigError.self) { try permissions("[permission.review]\n\(line)") }
        
        // Then
        #expect(refusal?.message == message)
    }
    
    @Test("the report holds every name and kind with its words, and whether the file wrote them")
    func reportHoldsEveryNameAndKind() throws {
        // Given
        let toml = "[permission.read]\nclaude-cli = [\"--tools\", \"Read\"]\n[permission.review]\ncodex-cli = []"
        let url = try temporary.write(toml, to: "report.toml")
        
        // When
        let report = try ConfigLoader.loadWithSources(
            configPath: url.path,
            instanceHome: temporary.url,
            environment: [:]
        )
        
        // Then
        let sut = Dictionary(
            uniqueKeysWithValues: report.entries
                .filter { entry in entry.key.hasPrefix("permission.") }
                .map { entry in (entry.key, "\(entry.value) \(entry.source.label)") }
        )
        
        #expect(sut.count == 10)
        #expect(sut["permission.read.claude-cli"] == "[\"--tools\",\"Read\"] toml")
        #expect(sut["permission.read.openai-compat"] == "[] default")
        #expect(sut["permission.full.claude-cli"] == "[\"--permission-mode\",\"bypassPermissions\"] default")
        #expect(sut["permission.review.codex-cli"] == "[] toml")
    }
    
    // MARK: - Public
    // MARK: - Private
    private func permissions(_ toml: String) throws -> [Permission] {
        let url = try temporary.write(toml, to: "config-\(UUID().uuidString).toml")
        
        return try ConfigLoader.loadResolved(
            configPath: url.path,
            instanceHome: temporary.url,
            environment: [:]
        ).config.permissions
    }
    
    private func permission(_ name: String, in toml: String) throws -> Permission {
        try #require(try permissions(toml).first { permission in permission.name == name })
    }
}
