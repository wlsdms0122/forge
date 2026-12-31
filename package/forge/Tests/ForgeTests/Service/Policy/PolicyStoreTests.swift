//
//  PolicyStoreTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("PolicyStore Tests")
struct PolicyStoreTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("policy")

    // MARK: - Initializer
    // MARK: - Test
    @Test("principal matches by exact match and wildcard")
    func principalExactAndWildcard() {
        #expect(Principal.matches(pattern: "cli:response", principal: "cli:response"))
        #expect(Principal.matches(pattern: "cli:*", principal: "cli:response"))
        #expect(Principal.matches(pattern: "*", principal: "cli:response"))
        #expect(!Principal.matches(pattern: "cli:response", principal: "cli:capture"))
        #expect(!Principal.matches(pattern: "admin:*", principal: "cli:response"))
    }
    
    @Test("Workflow names also match by pattern")
    func workflowPattern() {
        #expect(WorkflowPattern.matches(pattern: "capture", name: "capture"))
        #expect(WorkflowPattern.matches(pattern: "query.*", name: "query.foo"))
        #expect(WorkflowPattern.matches(pattern: "bank-*", name: "bank-jira-sync"))
        #expect(WorkflowPattern.matches(pattern: "*", name: "anything"))
        #expect(!WorkflowPattern.matches(pattern: "capture", name: "consolidate"))
        #expect(!WorkflowPattern.matches(pattern: "query.*", name: "search.foo"))
        #expect(!WorkflowPattern.matches(pattern: "bank-*", name: "consolidate"))
    }
    
    @Test("Basic allow decision")
    func allowsBasic() async throws {
        // Given
        let directory = try temporary.make("basic")
        defer { try? FileManager.default.removeItem(at: directory) }
        try writePolicy(#"""
        "cli:response":
          - capture
          - search
        """#, named: "workflow.yaml", in: directory)
        let store = PolicyStore(directory: directory)

        // When
        let allowed = await store.allows(principal: "cli:response", workflow: "capture")
        let denied = await store.allows(principal: "cli:response", workflow: "consolidate")
        let other = await store.allows(principal: "cli:capture", workflow: "capture")

        // Then
        #expect(allowed)
        #expect(!denied)
        #expect(!other)
    }
    
    @Test("Policies from multiple files merge as a union")
    func unionMerge() async throws {
        // Given
        let directory = try temporary.make("union")
        defer { try? FileManager.default.removeItem(at: directory) }
        try writePolicy(#"""
        "cli:response":
          - capture
        """#, named: "a.yaml", in: directory)
        try writePolicy(#"""
        "cli:response":
          - search
        "cli:*":
          - query
        """#, named: "b.yaml", in: directory)
        let store = PolicyStore(directory: directory)

        // When
        let snapshot = await store.reload().policy

        // Then
        #expect(Set(snapshot["cli:response"] ?? []) == ["capture", "search"])
        #expect(snapshot["cli:*"] == ["query"])
        let qOk = await store.allows(principal: "cli:capture", workflow: "query")
        #expect(qOk, "the cli:* pattern must match cli:capture")
    }
    
    @Test("File changes are re-read")
    func hotReload() async throws {
        let directory = try temporary.make("reload")
        defer { try? FileManager.default.removeItem(at: directory) }
        try writePolicy(#"""
        "cli:x":
          - a
        """#, named: "p.yaml", in: directory)
        let store = PolicyStore(directory: directory)
        let allowsA = await allows(store, "cli:x", "a"); #expect(allowsA)
        let allowsBBefore = await allows(store, "cli:x", "b"); #expect(!allowsBBefore)
        try await Task.sleep(for: .seconds(1))
        try writePolicy(#"""
        "cli:x":
          - a
          - b
        """#, named: "p.yaml", in: directory)
        let allowsBAfter = await allows(store, "cli:x", "b"); #expect(allowsBAfter)
    }
    
    @Test("A grant taken out of the file a link leads to is taken away")
    func editBehindALinkIsRead() async throws {
        // Given
        let directory = try temporary.make("linked")
        let target = try temporary.make("linked-target").appendingPathComponent("p.yaml")
        try "\"cli:x\": [a, b]\n".write(to: target, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(
            at: directory.appendingPathComponent("p.yaml"),
            withDestinationURL: target
        )
        let sut = PolicyStore(directory: directory)
        let before = await allows(sut, "cli:x", "b")

        // When
        try "\"cli:x\": [a]\n".write(to: target, atomically: true, encoding: .utf8)
        let after = await allows(sut, "cli:x", "b")

        // Then
        #expect(before)
        #expect(!after)
        #expect(await allows(sut, "cli:x", "a"))
    }

    @Test(
        "A link led to another file is read again, whatever the two files' times",
        arguments: ["\"cli:x\": [a]\n", ": [broken"]
    )
    func aLinkLedElsewhereIsRead(first: String) async throws {
        // Given
        let directory = try temporary.make("relinked")
        let targets = try temporary.make("relinked-target")
        let link = directory.appendingPathComponent("p.yaml")
        let old = targets.appendingPathComponent("old.yaml")
        let new = targets.appendingPathComponent("new.yaml")
        try first.write(to: old, atomically: true, encoding: .utf8)
        try "\"cli:x\": [b]\n".write(to: new, atomically: true, encoding: .utf8)

        for file in [old, new] {
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSinceReferenceDate: 800_000_000)],
                ofItemAtPath: file.path
            )
        }

        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: old)
        let sut = PolicyStore(directory: directory)
        let before = await allows(sut, "cli:x", "b")

        // When
        try FileManager.default.removeItem(at: link)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: new)
        let after = await allows(sut, "cli:x", "b")

        // Then
        #expect(!before)
        #expect(after)
        #expect(await !allows(sut, "cli:x", "a"))
    }

    @Test("Without a policy directory, nothing is allowed")
    func noDirectoryAllowsNothing() async throws {
        let store = PolicyStore(directory: nil)
        let result = await allows(store, "cli:any", "x"); #expect(!result)
    }
    
    @Test("Policies in subfolders are also read")
    func subfolderPolicyLoads() async throws {
        // Given
        let directory = try temporary.make("subfolder")
        defer { try? FileManager.default.removeItem(at: directory) }
        let sub = directory.appendingPathComponent("team")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try writePolicy(#"""
        "scheduler:bank":
          - bank-sync
        """#, named: "bank.yaml", in: sub)
        let store = PolicyStore(directory: directory)

        // When
        let allowed = await store.allows(principal: "scheduler:bank", workflow: "bank-sync")

        // Then
        #expect(allowed, "the subfolder policy (team/bank.yaml) must load via the recursive scan")
    }
    
    @Test("Files starting with a dot are not read as policy")
    func hiddenDotfilePolicyExcluded() async throws {
        // Given
        let directory = try temporary.make("hidden")
        defer { try? FileManager.default.removeItem(at: directory) }
        try writePolicy(#"""
        "cli:sneaky":
          - "*"
        """#, named: ".sneaky.yaml", in: directory)
        let store = PolicyStore(directory: directory)

        // When
        let result = await allows(store, "cli:sneaky", "anything")

        // Then
        #expect(!result, "leading-dot hidden files are excluded via skipsHiddenFiles (consistent with the write gate StoreScan.isSafeID)")
    }
    
    @Test("A broken file surfaces via failures and valid files keep loading")
    func surfacesDecodeFailure() async throws {
        // Given
        let directory = try temporary.make("decode-failure")
        try "cli:*: [ok-wf]\n".write(
            to: directory.appendingPathComponent("good.yaml"), atomically: true, encoding: .utf8)
        try ": [broken".write(
            to: directory.appendingPathComponent("broken.yaml"), atomically: true, encoding: .utf8)
        let store = PolicyStore(directory: directory)

        // When
        let failures = await store.reload().failures

        // Then
        #expect(failures.map(\.path) == ["broken.yaml"])
        #expect(await store.allows(principal: "cli:x", workflow: "ok-wf"), "valid files keep loading")
    }


    @Test("a workflow of a package starts another of the same one, and nothing else unasked", arguments: [
        ("cli:tool:a.yaml", "tool:b/c.yaml", true),
        ("cli:tool:a.yaml", "other:b.yaml", false),
        ("cli:tool:a.yaml", "b.yaml", false),
        ("cli:tool:a.yaml", "tool/b.yaml", false),
        ("cli:a.yaml", "tool:b.yaml", false),
        ("cli:tool/a.yaml", "tool:b.yaml", false),
        ("service:tool:a", "tool:b.yaml", false),
        ("tool:a", "tool:b.yaml", false)
    ])
    func insideAnPackage(principal: String, workflow: String, isAllowed: Bool) async {
        // Given
        let sut = PolicyStore(directory: nil)
        
        // When
        let allowed = await sut.allows(principal: principal, workflow: workflow)
        
        // Then
        #expect(allowed == isAllowed)
    }
    
    @Test("a pattern of the files reaches an address as it is written")
    func patternOfAnAddress() async {
        // Given
        let sut = PolicyStore(seed: ["cli:tool:*": ["agent/*"], "a": ["tool:*"], "b": ["mail/*"]])
        
        // When
        // Then
        #expect(await sut.allows(principal: "cli:tool:x.yaml", workflow: "agent/y.yaml"))
        #expect(await sut.allows(principal: "a", workflow: "tool:mail/x.yaml"))
        #expect(await !sut.allows(principal: "b", workflow: "tool:mail/x.yaml"))
    }
    
    @Test("whoever runs the instance starts what no file grants, and nobody else does", arguments: [
        ("system:admin", true),
        ("admin:jineun", true),
        ("admin:", false),
        ("admin:a b", false),
        ("system:runner", false),
        ("service:admin", false),
        ("cli:admin:x", false)
    ])
    func administratorIsNotAsked(principal: String, isAllowed: Bool) async {
        // Given
        let sut = PolicyStore(directory: nil)
        
        // When
        let allowed = await sut.allows(principal: principal, workflow: "x.yaml")
        
        // Then
        #expect(allowed == isAllowed)
    }
    
    // MARK: - Private
    
    private func writePolicy(_ yaml: String, named filename: String, in directory: URL) throws {
        let url = directory.appendingPathComponent(filename)
        try yaml.write(to: url, atomically: true, encoding: .utf8)
    }
    
    private func allows(_ store: PolicyStore, _ principal: String, _ workflow: String) async -> Bool {
        await store.allows(principal: principal, workflow: workflow)
    }
}
