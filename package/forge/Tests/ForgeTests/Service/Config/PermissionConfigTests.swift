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
        let sut = try #require(try permission("read", in: "").words[.claude])
        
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
        let sut = try #require(try permission("write", in: "").words[.claude])
        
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
        let read = try #require(try permission("read", in: "").words[.codex])
        let write = try #require(try permission("write", in: "").words[.codex])
        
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
    
    @Test("read and write hold agy to the tools of an agent of Forge's, in a mode that asks for the rest", arguments: [
        ("read", ["read_file", "list_dir", "find_by_name", "grep_search"]),
        ("write", ["read_file", "list_dir", "find_by_name", "grep_search", "write_file", "edit_file"])
    ])
    func readAndWriteOnAgy(name: String, tools: [String]) throws {
        // Given
        
        // When
        let words = try #require(try permission(name, in: "").words[.antigravity])
        
        // Then
        let value = { (option: String) in words.firstIndex(of: option).map { index in words[index + 1] } }
        let agent = try #require(value("--agent").flatMap(AntigravityAgent.init))
        let settings = try JSONDecoder().decode(JSONValue.self, from: Data(#require(value("--settings")).utf8))
        #expect(agent.definition.contains("tools: [\(tools.joined(separator: ", "))]\n"))
        #expect(settings["agentMode"]?.stringValue ?? value("--mode") == (name == "read" ? "" : "accept-edits"))
        #expect(settings["toolPermission"] == "request-review")
        #expect(settings["permissions"]?["allow"] == ["read_file(*)"])
        #expect(settings["permissions"]?["deny"]?.arrayValue?.contains("command(*)") == true)
    }
    
    @Test("full holds nothing back on any kind")
    func fullHoldsNothingBack() throws {
        // Given
        
        // When
        let sut = try permission("full", in: "")
        
        // Then
        #expect(sut.words[.claude] == ["--permission-mode", "bypassPermissions"])
        #expect(sut.words[.codex] == ["--dangerously-bypass-approvals-and-sandbox"])
        #expect(sut.words[.antigravity] == ["--dangerously-skip-permissions"])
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
        claude = ["--tools", "Read,Bash", "--allowedTools", "Bash(git *)"]
        openai-compat = ["git *", "ls"]
        """
        
        // When
        let sut = try permission("review", in: toml)
        
        // Then
        #expect(try permissions(toml).map(\.name) == ["full", "read", "review", "write"])
        #expect(sut.words[.claude] == ["--tools", "Read,Bash", "--allowedTools", "Bash(git *)"])
        #expect(sut.words[.codex] == nil)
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
        #expect(sut.words[.claude] == shipped.words[.claude])
        #expect(sut.words[.codex] == shipped.words[.codex])
    }
    
    @Test("an option Forge writes itself is refused, naming the permission, the kind and the option", arguments: [
        ("claude", "-p"),
        ("claude", "--print"),
        ("claude", "--"),
        ("claude", "--model"),
        ("claude", "--effort"),
        ("claude", "--input-format"),
        ("claude", "--output-format"),
        ("claude", "--session-id"),
        ("claude", "--resume"),
        ("claude", "--settings"),
        ("codex", "--model"),
        ("codex", "--json"),
        ("codex", "--image"),
        ("codex", "-i"),
        ("codex", "model_reasoning_effort"),
        ("codex", "hooks.state"),
        ("codex", "hooks"),
        ("codex", "shell_environment_policy.inherit"),
        ("agy", "-p"),
        ("agy", "--model"),
        ("agy", "--effort"),
        ("agy", "--conversation"),
        ("agy", "--continue"),
        ("agy", "--output-format"),
        ("agy", "--server")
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
        claude = ["--append-system-prompt", "hooks.x=1"]
        codex = ["--enable", "hooks", "-c", "tools.hooks=1"]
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
            "work = [\"x\"]",
            "config [permission.review]: unknown key 'work'; known keys: agy, claude, codex, openai-compat"
        ),
        ("claude = \"--tools\"", "config [permission.review]: 'claude' must be array, given string"),
        ("codex = [1]", "config [permission.review]: 'codex' must be an array of strings")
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
        let toml = "[permission.read]\nclaude = [\"--tools\", \"Read\"]\n[permission.review]\ncodex = []"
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
        
        #expect(sut.count == 13)
        #expect(sut["permission.read.claude"] == "[\"--tools\",\"Read\"] toml")
        #expect(sut["permission.read.openai-compat"] == "[] default")
        #expect(sut["permission.full.claude"] == "[\"--permission-mode\",\"bypassPermissions\"] default")
        #expect(sut["permission.review.codex"] == "[] toml")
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
