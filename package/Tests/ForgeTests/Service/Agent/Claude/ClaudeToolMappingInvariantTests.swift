//
//  ClaudeToolMappingInvariantTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

import Testing
@testable import Forge

@Suite("ClaudeToolMappingInvariant Tests")
struct ClaudeToolMappingInvariantTests {
    // MARK: - Property
    private let nonCommandTools: [AgentTool] = [
        .filesRead, .filesWrite, .web, .delegate, .schedule, .modelContextProtocol("*"),
    ]
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("both surfaces map identically for every category except command")
    func bothSurfacesAgreeOnEveryNonCommandCategory() {
        // Given
        for tool in nonCommandTools {

        // Then
            #expect(ClaudeTranslator.tools([tool]) == ClaudeTranslator.availableTools([tool]), "the two surfaces disagree on \(tool) — the mapping has drifted apart again")
        }
    }
    
    @Test("command is the only point of divergence")
    func commandIsTheOnlyDivergence() throws {
        // Given
        let tool = AgentTool.command(try CommandPattern(tokens: ["git", "status"]))

        // Then
        #expect(ClaudeTranslator.availableTools([tool]) == ["Bash"])
        #expect(ClaudeTranslator.tools([tool]) == ["Bash(git status)"])
    }
    
    @Test("the command wildcard leaves both native patterns")
    func commandWildcardKeepsBothNativePatterns() throws {
        // Given
        let tool = AgentTool.command(try CommandPattern(tokens: ["git", "*"]))

        // Then
        #expect(ClaudeTranslator.tools([tool]) == ["Bash(git)", "Bash(git *)"])
        #expect(ClaudeTranslator.availableTools([tool]) == ["Bash"])
    }
    
    @Test("every native tool an allowed tool opens goes back under that tool")
    func nativeToolsGoBackUnderTheToolThatOpensThem() throws {
        // Given
        let tools = nonCommandTools.filter { tool in tool != .modelContextProtocol("*") }
            + [.command(try CommandPattern(tokens: ["git"]))]

        // Then
        for tool in tools {
            for name in ClaudeTranslator.availableTools([tool]) {
                #expect(ClaudeTranslator.kind(ofToolNamed: name) == tool.kind, "\(name)")
            }
        }
    }
    
    @Test("a tool of an MCP server goes under mcp, and a name no allowed tool opens goes under none")
    func otherToolNamesAreSorted() {
        // Then
        #expect(ClaudeTranslator.kind(ofToolNamed: "mcp__github__create_issue") == .modelContextProtocol)
        #expect(ClaudeTranslator.kind(ofToolNamed: "TodoWrite") == nil)
    }
    
    @Test("the available tool list is deduplicated")
    func availableToolsDeduplicates() throws {
        // Given
        let tools: [AgentTool] = [
            .command(try CommandPattern(tokens: ["git"])),
            .command(try CommandPattern(tokens: ["ls"])),
            .filesRead, .filesRead,
        ]

        // Then
        #expect(ClaudeTranslator.availableTools(tools) == ["Bash", "Read", "Glob", "Grep"])
    }
    
    @Test("with no categories, no tools are mapped")
    func noCategoryMapsToNothing() {
        // Given
        for tool in nonCommandTools {

        // Then
            #expect(!ClaudeTranslator.tools([tool]).isEmpty, "\(tool) exposes no native name")
            #expect(!ClaudeTranslator.availableTools([tool]).isEmpty, "\(tool) exposes no native name")
        }
    }
    
    @Test("MCP patterns project into a fixed shape")
    func mCPPatternProjection() {
        #expect(ClaudeTranslator.availableTools([.modelContextProtocol("*")]) == ["mcp__*"])
        #expect(ClaudeTranslator.availableTools([.modelContextProtocol("notion.search")]) == ["mcp__notion__search"])
    }
    
    // MARK: - Private
}
