//
//  ScheduleTests.swift
//  ForgeTests
//
//  Created by JSilver on 10/25/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("Schedule Tests")
struct ScheduleTests {
    // MARK: - Property
    /// What a file holds beside what the schedule is.
    private let kept = #""maker":"cli:make.yaml","enabled":true,"created_at":"2026-01-01T00:00:00Z","counts_from":"2026-01-01T00:00:00Z""#

    // MARK: - Initializer
    // MARK: - Test
    @Test("A schedule with an inline spec runs as the inline sigil")
    func inlineSpecRunsAsInline() throws {
        // Given
        let json = #"{"every":"1h","spec":{"body":[]},\#(kept)}"#

        // When
        let sut = try JSONDecoder().decode(MadeSchedule.self, from: Data(json.utf8)).schedule

        // Then
        #expect(sut.workflow == Workflow.inlineSigil)
        #expect(sut.spec == ["body": []])
    }

    @Test("A schedule writing a workflow and a spec both is refused")
    func workflowAndSpecRefused() throws {
        // Given
        let json = #"{"workflow":"<inline>","every":"1h","spec":{"body":[]},\#(kept)}"#

        // When
        let error = #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(MadeSchedule.self, from: Data(json.utf8))
        }

        // Then
        guard case let .dataCorrupted(context)? = error else {
            Issue.record("expected dataCorrupted, got \(String(describing: error))")

            return
        }

        #expect(context.debugDescription.contains("mutually exclusive"))
    }

    @Test("A schedule with an inline spec writes no workflow")
    func inlineSpecWritesNoWorkflow() throws {
        // Given
        let schedule = Schedule(
            id: "s",
            workflow: Workflow.inlineSigil,
            trigger: .every(Interval(seconds: 60)),
            spec: ["body": []]
        )
        let sut = MadeSchedule(schedule, standing: ScheduleStanding(from: .now, by: schedule.trigger))

        // When
        let written = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(sut))

        // Then
        #expect(written.objectValue?["workflow"] == nil)
        #expect(written.objectValue?["id"] == nil)
    }

    @Test("A file that lacks one of what the daemon keeps is refused, and says which", arguments: [
        "maker",
        "enabled",
        "created_at",
        "counts_from"
    ])
    func missingPartRefused(name: String) throws {
        // Given
        let whole = try JSONDecoder().decode([String: JSONValue].self, from: Data("{\(kept)}".utf8))
            .merging(["workflow": "a.yaml", "every": "1h"]) { one, _ in one }
        
        // When
        let error = #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(
                MadeSchedule.self,
                from: JSONEncoder().encode(whole.filter { key, _ in key != name })
            )
        }
        
        // Then
        #expect("\(try #require(error))".contains(name))
    }

    @Test("An admin's is of whoever else changes it, and any other stays its maker's", arguments: [
        ("system:admin", "system:runner", "system:runner"),
        ("system:admin", "admin:me", "system:admin"),
        ("cli:make.yaml", "system:runner", "cli:make.yaml"),
        ("cli:make.yaml", "system:admin", "cli:make.yaml")
    ])
    func makerOfAChangedOne(maker: String, principal: String, expected: String) {
        // Given
        let sut = Schedule(id: "s", workflow: "a.yaml", trigger: .every(Interval(seconds: 60)), maker: maker)
        
        // When
        let changed = sut.changed(with: ScheduleFields(concurrency: .skip), by: principal)
        
        // Then
        #expect(changed.maker == expected)
    }
    
    // MARK: - Public
    // MARK: - Private
}
