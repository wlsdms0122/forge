//
//  WorkflowReader.swift
//  Forge
//
//  Created by JSilver on 11/1/26.
//

import Foundation
import Warp
import WarpYAML

// The workflows a daemon runs, read when one is named. A workflow is the
// file at a path, built over the vocabulary when it is asked
// for and built again only where the file changed since; an inline spec is
// one procedure handed in place of a path.
actor WorkflowReader {
    private struct Entry {
        // MARK: - Property
        let workflow: Workflow
        // The file the path leads to through any link, and when it changed.
        let target: URL
        let mtime: Date

        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }

    // MARK: - Property
    // What the workflows are written over, which every run of one links.
    let vocabulary: ForgeVocabulary

    private let workingDirectory: WorkingDirectory
    private let builder: WorkflowBuilder
    private var built: [String: Entry] = [:]

    // MARK: - Initializer
    init(workingDirectory: WorkingDirectory, builder: WorkflowBuilder) {
        self.workingDirectory = workingDirectory
        self.vocabulary = builder.vocabulary
        self.builder = builder
    }

    // MARK: - Public
    // The workflow at this path. The path is its identity, which a policy
    // matches.
    func workflow(at path: String) async throws -> Workflow {
        guard path != Workflow.inlineSigil else {
            throw ResourceError("'\(path)' names an inline spec, not a file")
        }

        guard let url = try await workingDirectory.file(at: path) else {
            built[path] = nil

            throw WorkflowNotFound("workflow \(workingDirectory.absence(of: path))")
        }

        // `resourceValues` reads a link's own values.
        let target = url.resolvingSymlinksInPath()
        let mtime = (try? target.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            ?? .distantPast

        if let entry = built[path], entry.target == target, entry.mtime == mtime { return entry.workflow }

        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            let workflow = try await builder.workflow(at: path, text: text)

            built[path] = Entry(workflow: workflow, target: target, mtime: mtime)

            return workflow
        } catch {
            built[path] = nil

            throw WorkflowValidationError("workflow '\(path)' is broken: \(Self.reason(error))")
        }
    }

    // An inline spec: one procedure written in the YAML notation, read and
    // built as the entry of a file that uses the library.
    func inline(_ spec: [String: JSONValue]) async throws -> Workflow {
        var procedure = spec

        procedure["access"] = .string("public")

        let written = JSONValue.object([
            "uses": .array([.string(ForgeVocabulary.module.spelling)]),
            "procedures": .object([Workflow.entry: .object(procedure)])
        ])
        let encoder = JSONEncoder()

        // Sorted, so a refusal's position in the spec's text is the same on
        // every read.
        encoder.outputFormatting = .sortedKeys

        do {
            return try await builder.workflow(
                at: Workflow.inlineSigil,
                text: String(decoding: try encoder.encode(written), as: UTF8.self),
                hasLines: false
            )
        } catch {
            throw WorkflowValidationError("the inline spec is broken: \(Self.reason(error))")
        }
    }

    // MARK: - Private
    private static func reason(_ error: any Error) -> String {
        (error as? WorkflowValidationError)?.message ?? "\(error)"
    }
}
