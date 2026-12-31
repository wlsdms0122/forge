//
//  ServeCommand.swift
//  InboxCLI
//
//  Created by JSilver on 12/25/26.
//

import ArgumentParser
import ForgeService
import Foundation
import Inbox

struct ServeCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "serve",
        abstract: "Run the service, registered with forge as `inbox`.",
        discussion: """
            Runs until forge leaves, and exits 1 then: the daemon that supervises
            it starts it again. It also exits 1 where the ledger does not read or
            cannot be written, or another `serve` keeps it. A ledger that does not
            read is not touched.
            """
    )
    
    @Option(help: """
        The file the questions and the answers are kept in. Its directory has to exist. Left out, it is `inbox.json` \
        in the folder FORGE_STATE names, which a daemon gives to what it starts.
        """)
    var file: String?
    
    // MARK: - Initializer
    // MARK: - Public
    func run() throws {
        let ledger = try ReplacedFile<Ledger>(path: try path(), name: "ledger")
        var host = ServiceHost(try InboxService(file: ledger))
        
        try host.run()
    }
    
    // MARK: - Private
    private func path() throws -> String {
        if let file { return file }
        
        guard let state = ProcessInfo.processInfo.environment["FORGE_STATE"], !state.isEmpty else {
            throw ValidationError("There is no folder to keep the questions in: write --file, or set FORGE_STATE.")
        }
        
        return "\(state)/inbox.json"
    }
}
