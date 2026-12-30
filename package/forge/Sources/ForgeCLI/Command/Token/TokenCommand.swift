//
//  TokenCommand.swift
//  ForgeCLI
//
//  Created by JSilver on 8/8/26.
//

import ArgumentParser
import Foundation

struct TokenCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "token",
        abstract: "Issue a daemon-signed bearer token.",
        discussion: """
            The daemon signs tokens with a random seed minted at boot and
            kept only in memory. A restart invalidates every token, and
            clients re-issue on rejection.

            You need no token of your own: a request without one, from the
            user the daemon runs as, is system:admin's. Issue one for whoever
            is to be somebody else: admin:<user> may do all you may under
            another name, and system:runner starts what the policy grants
            it, looks after services and reloads.

            Only an admin (system:admin / admin:<user>) may issue. What a
            workflow starts holds the cli:<path> token of its run, whoever
            started that, and is that run for as long as it holds it. forge
            does not keep a program from dropping its token: what an agent
            may run is what does.

            A program that starts the daemon and wants a system:admin token
            sets FORGE_BOOTSTRAP_FD to a descriptor it reads.

            Issuable principals: system:runner, system:admin, admin:<user>.
            cli:<path> tokens are minted internally at spawn only.
            """,
        subcommands: [TokenIssueCommand.self]
    )
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
