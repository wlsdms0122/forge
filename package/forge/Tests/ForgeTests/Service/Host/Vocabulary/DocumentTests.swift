//
//  DocumentTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/18/26.
//

import Foundation
import Testing
@testable import Forge

// An example nobody runs drifts, and is seen to once an author copies it and
// the build refuses.
@Suite("The guide's examples")
struct DocumentTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("every workflow the guide prints loads and builds, and the verbs its table names are those of the library")
    func theExamplesLoad() async throws {
        // Given
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("../../../../../../../document/Workflow.md")
            .standardizedFileURL
        let guide = try String(contentsOf: url, encoding: .utf8)
        let sut = guide.components(separatedBy: "```yaml runnable\n").dropFirst()
            .compactMap { rest in rest.components(separatedBy: "\n```").first }
        let verbs = try ForgeVocabulary.shipped.get().verbs.compactMap { verb in verb.spelling.split(separator: ".").last }

        // Then
        #expect(!sut.isEmpty)

        for written in sut {
            // When, Then
            await #expect(throws: Never.self) { try await Self.build(written) }
        }

        for verb in verbs { #expect(guide.contains("\n| `\(verb)`"), "the table of verbs has no \(verb)") }
    }

    @Test("a workflow whose entry is not a public `main` does not pass as one")
    func aRefusedExampleDoesNotLoad() async throws {
        // Given
        let written = """
            procedures:
              tour:
                access: public
                returns: Int
                result: 1
            """

        // When
        let sut = await #expect(throws: WorkflowValidationError.self) { try await Self.build(written) }

        // Then
        #expect(sut?.message.contains("'\(Workflow.entry)'") == true, "\(String(describing: sut))")
    }

    // MARK: - Public
    // MARK: - Private
    // Read and built the way the daemon reads a workflow file, so an example
    // the daemon would refuse cannot pass here.
    private static func build(_ written: String) async throws {
        _ = try await WorkflowBuilder.shipped.get().workflow(at: "document/Workflow.md", text: written)
    }
}
