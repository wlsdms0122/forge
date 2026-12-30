//
//  PolicyCommand.swift
//  ForgeCLI
//
//  Created by JSilver on 8/8/26.
//

import ArgumentParser
import Foundation

struct PolicyCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "policy",
        abstract: "Inspect the ACL policy that gates `workflow dispatch`.",
        discussion: """
            Every dispatch (a `workflow dispatch` call, a schedule's fire,
            and a workflow's `dispatch` step) is gated by YAML files
            under the policy dir (`[directory] policy`, default `<instanceHome>/policy`). An
            admin is not asked for it: system:admin, which you are without a
            token, and admin:<user> may start everything. Each file is a flat
            mapping of principal patterns to workflow path patterns.
            Multiple files are union-merged by principal key, and changes
            hot-reload on next dispatch.

            The starter is asked only whether it may start the workflow,
            and the run then acts as cli:<path>, whoever started it. So
            letting a principal start a workflow lets it have done what
            that workflow may do.

            Pattern matching:
                exact:            "cli:bot/response.yaml"
                class wildcard:   "cli:*"
                global wildcard:  "*"

            Principal classes:
                cli:<path>               a run of that workflow (daemon mints)
                service:<name>           managed service (supervisor mints)
                system:runner            a program that runs workflows for others
                system:schedule:<id>     a schedule's fire, checked at each fire
                                         unless an admin made or wrote it
            """,
        subcommands: [
            PolicyListCommand.self,
            PolicyCheckCommand.self
        ]
    )
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
