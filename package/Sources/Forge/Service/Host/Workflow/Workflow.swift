//
//  Workflow.swift
//  Forge
//
//  Created by JSilver on 10/24/26.
//

import Foundation
import Warp
import WarpYAML

// A workflow as a daemon runs it: its path, or the inline
// sigil in its place, the prose its file writes beside its entry,
// the contract a caller fills in, and the module the host runs.
struct Workflow: Sendable {
    // MARK: - Property
    // The procedure a run starts from.
    static let entry = "main"

    // What stands in an inline spec's path. No file is read under this
    // spelling, so a policy entry for it grants inline specs only.
    static let inlineSigil = "<inline>"

    let path: String
    let description: String?
    let contract: WorkflowContract
    let module: Warp.Module
    // The module built and linked, which a run of the workflow runs.
    let image: Image

    // MARK: - Initializer
    init(path: String, module: Warp.Module, image: Image, documentation: Documentation) throws {
        guard let procedure = module.procedures[try Warp.Name(Self.entry)] else {
            throw WorkflowValidationError("workflow '\(path)' declares no procedure '\(Self.entry)'")
        }

        let entry = try WarpYAML.Name(Self.entry)
        let hints = documentation.hints[entry] ?? [:]

        self.path = path
        self.description = documentation.descriptions[entry]
        self.contract = WorkflowContract(
            of: procedure.signature,
            hints: Dictionary(uniqueKeysWithValues: hints.map { parameter, hint in (parameter.spelling, hint) })
        )
        self.module = module
        self.image = image
    }

    // MARK: - Public
    // The inputs a caller wrote in JSON, each read as what the entry declares
    // it. One the entry does not declare is read as it is written, and the run
    // refuses it.
    func inputs(_ json: [String: JSONValue]) throws -> [String: Warp.Value] {
        let parameters = module.procedures[try Warp.Name(Self.entry)]?.signature.parameters ?? []
        let types = Dictionary(
            parameters.map { parameter in (parameter.name.spelling, parameter.type) },
            uniquingKeysWith: { first, _ in first }
        )

        return try Dictionary(
            uniqueKeysWithValues: json.map { name, value in
                (name, try ValueBridge.value(value, as: types[name] ?? .any, in: image.types.types))
            }
        )
    }

    // MARK: - Private
}
