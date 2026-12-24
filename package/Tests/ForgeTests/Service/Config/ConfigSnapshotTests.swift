//
//  ConfigSnapshotTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

@testable import Forge
import Testing

@Suite("ConfigSnapshot Tests")
struct ConfigSnapshotTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("A replacement puts a key in force, and one read at start keeps its entry and waits")
    func replacementKeepsWhatIsReadAtStart() async {
        // Given
        let sut = ConfigSnapshot(
            ConfigReport(tomlPath: nil, entries: [
                Self.pool("10", .builtin),
                Self.entry("provider.gone", "old"),
                Self.entry("service.slack", "old"),
                Self.entry("service.same", "same")
            ]),
            invoke: Self.invoke()
        )
        
        // When
        let change = await sut.replace(
            with: ConfigReport(tomlPath: "/a.toml", entries: [
                Self.pool("9", .toml),
                Self.entry("service.slack", "new"),
                Self.entry("service.same", "same"),
                Self.entry("service.jira", "added")
            ]),
            invoke: Self.invoke()
        )
        
        // Then
        let report = await sut.report
        
        #expect(change.applied == ["provider.gone", "service.jira", "service.slack"])
        #expect(change.restart == ["pool.maximum_concurrent_steps"])
        #expect(report.tomlPath == "/a.toml")
        #expect(report.entries.map(\.key) == [
            "pool.maximum_concurrent_steps", "service.slack", "service.same", "service.jira"
        ])
        #expect(report.entries.map(\.value) == ["10", "new", "same", "added"])
        #expect(report.entries.first?.source.label == ConfigSource.builtin.label)
    }
    
    @Test("A key that waits is told at each replacement, until the file has the value in force again")
    func waitingKeyIsToldAgain() async {
        // Given
        let sut = ConfigSnapshot(
            ConfigReport(tomlPath: nil, entries: [Self.pool("10", .builtin)]),
            invoke: Self.invoke()
        )
        let changed = ConfigReport(tomlPath: nil, entries: [Self.pool("9", .toml)])
        let restored = ConfigReport(tomlPath: nil, entries: [Self.pool("10", .toml)])
        
        // When
        let first = await sut.replace(with: changed, invoke: Self.invoke())
        let second = await sut.replace(with: changed, invoke: Self.invoke())
        let third = await sut.replace(with: restored, invoke: Self.invoke())
        
        // Then
        #expect(first.restart == ["pool.maximum_concurrent_steps"])
        #expect(second == first)
        #expect(third == ConfigChange(applied: [], restart: []))
    }
    
    @Test("A prompt file whose text changed is applied though its path is the same")
    func changedPromptTextIsApplied() async {
        // Given
        let report = ConfigReport(tomlPath: nil, entries: [Self.entry("session.compaction_prompt", "/a.md")])
        let sut = ConfigSnapshot(report, invoke: Self.invoke(prompt: "before"))
        
        // When
        let change = await sut.replace(with: report, invoke: Self.invoke(prompt: "after"))
        
        // Then
        #expect(change == ConfigChange(applied: ["session.compaction_prompt"], restart: []))
        #expect(await sut.invoke.compaction.summary.request == "after")
    }
    
    // MARK: - Public
    // MARK: - Private
    private static func pool(_ value: String, _ source: ConfigSource) -> ConfigReport.Entry {
        ConfigReport.Entry(
            key: "pool.maximum_concurrent_steps",
            value: value,
            source: source,
            isReadAtStart: true
        )
    }
    
    private static func entry(_ key: String, _ value: String) -> ConfigReport.Entry {
        ConfigReport.Entry(key: key, value: value, source: .toml, isReadAtStart: false)
    }
    
    private static func invoke(prompt: String = "summarize") -> InvokeConfiguration {
        InvokeConfiguration(
            backends: BackendRegistry([:]),
            compaction: CompactionSettings(summary: SummaryCompaction(request: prompt))
        )
    }
}
