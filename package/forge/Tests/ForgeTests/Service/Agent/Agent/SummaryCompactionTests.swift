//
//  SummaryCompactionTests.swift
//  ForgeTests
//
//  Created by JSilver on 11/23/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("SummaryCompaction Tests")
struct SummaryCompactionTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("the prompt that ships is what lib holds")
    func promptIsWhatTheRepositoryHolds() throws {
        // Given
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // Agent
            .deletingLastPathComponent()   // Agent
            .deletingLastPathComponent()   // Service
            .deletingLastPathComponent()   // ForgeTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // forge
            .deletingLastPathComponent()   // package
            .deletingLastPathComponent()   // the repository
            .appendingPathComponent("lib")
            .appendingPathComponent("prompt/Compaction.prompt.md")

        // When
        let written = try String(contentsOf: url, encoding: .utf8)

        // Then
        #expect(
            SummaryCompaction().request == written.trimmingCharacters(in: .newlines),
            "lib/prompt/Compaction.prompt.md differs from what ships. Run tool/embed-library.sh"
        )
    }

    @Test(
        "the summary is what the answer holds inside its tags, or all of an answer without them",
        arguments: [
            ("<analysis>\nturn by turn\n</analysis>\n<summary>\n1. Request: ship it\n</summary>\n", "1. Request: ship it"),
            ("  the whole answer\n", "the whole answer")
        ]
    )
    func summaryComesFromTags(answer: String, expected: String) throws {
        // Given
        let sut = SummaryCompaction()

        // When
        let summary = try sut.summary(in: answer)

        // Then
        #expect(summary == expected)
    }

    @Test("an answer that holds no summary is refused")
    func emptySummaryIsRefused() {
        // Given
        let sut = SummaryCompaction()

        // Then
        #expect(throws: BackendProtocolViolation.self) {
            _ = try sut.summary(in: "<summary>\n</summary>")
        }
    }

    @Test("a conversation opens with the summary and the prompt, and no word beside them")
    func openingIsTheSummaryAndThePrompt() {
        // Given
        let sut = SummaryCompaction()

        // When
        let opening = sut.opening("go on", after: "1. Request: ship it")

        // Then
        #expect(opening == "<summary>\n1. Request: ship it\n</summary>\n\ngo on")
    }

    @Test("a journal summary request wraps the journal in conversation tags ahead of the prompt")
    func journalRequestWrapsJournalAheadOfPrompt() {
        // Given
        let sut = SummaryCompaction(request: "summarize it")

        // When
        let prompt = sut.journalRequest(for: "[user]\nhello")

        // Then
        #expect(prompt == "<conversation>\n[user]\nhello\n</conversation>\n\nsummarize it")
    }

    // MARK: - Private
}
