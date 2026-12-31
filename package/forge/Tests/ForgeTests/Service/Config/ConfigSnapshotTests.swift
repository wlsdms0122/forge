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
                Self.retention("7", .builtin),
                Self.entry("provider.gone", "old"),
                Self.entry("service.slack", "old"),
                Self.entry("service.same", "same")
            ]),
            invoke: Self.invoke()
        )
        
        // When
        let change = await sut.replace(
            with: ConfigReport(tomlPath: "/a.toml", entries: [
                Self.retention("9", .toml),
                Self.entry("service.slack", "new"),
                Self.entry("service.same", "same"),
                Self.entry("service.jira", "added")
            ]),
            invoke: Self.invoke()
        )
        
        // Then
        let report = await sut.report
        
        #expect(change.applied == ["provider.gone", "service.jira", "service.slack"])
        #expect(change.restart == ["session.retention_days"])
        #expect(report.tomlPath == "/a.toml")
        #expect(report.entries.map(\.key) == [
            "session.retention_days", "service.slack", "service.same", "service.jira"
        ])
        #expect(report.entries.map(\.value) == ["7", "new", "same", "added"])
        #expect(report.entries.first?.source.label == ConfigSource.builtin.label)
    }
    
    @Test("A key that waits is told at each replacement, until the file has the value in force again")
    func waitingKeyIsToldAgain() async {
        // Given
        let sut = ConfigSnapshot(
            ConfigReport(tomlPath: nil, entries: [Self.retention("7", .builtin)]),
            invoke: Self.invoke()
        )
        let changed = ConfigReport(tomlPath: nil, entries: [Self.retention("9", .toml)])
        let restored = ConfigReport(tomlPath: nil, entries: [Self.retention("7", .toml)])
        
        // When
        let first = await sut.replace(with: changed, invoke: Self.invoke())
        let second = await sut.replace(with: changed, invoke: Self.invoke())
        let third = await sut.replace(with: restored, invoke: Self.invoke())
        
        // Then
        #expect(first.restart == ["session.retention_days"])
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
    @Test("a key read at start that comes or goes waits, and the report tells what is in force")
    func keysReadAtStartThatComeAndGo() async {
        // Given
        let sut = ConfigSnapshot(
            ConfigReport(tomlPath: nil, entries: [
                .init(key: "package.gone", value: "/a", source: .toml, isReadAtStart: true)
            ]),
            invoke: Self.invoke()
        )
        
        // When
        let change = await sut.replace(
            with: ConfigReport(tomlPath: nil, entries: [
                .init(key: "package.come", value: "/b", source: .toml, isReadAtStart: true)
            ]),
            invoke: Self.invoke()
        )
        
        // Then
        #expect(change.applied.isEmpty)
        #expect(change.restart == ["package.come", "package.gone"])
        #expect(await sut.report.entries.map(\.key) == ["package.gone"])
    }
    
    // MARK: - Private
    private static func retention(_ value: String, _ source: ConfigSource) -> ConfigReport.Entry {
        ConfigReport.Entry(
            key: "session.retention_days",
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
