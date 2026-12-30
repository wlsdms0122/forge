//
//  ServeCommand.swift
//  JobCLI
//
//  Created by JSilver on 12/28/26.
//

import ArgumentParser
import ForgeService
import Job

struct ServeCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "serve",
        abstract: "Run the service, registered with forge as `job`.",
        discussion: """
            Runs until forge leaves, and exits 1 then: the daemon that supervises
            it starts it again. It also exits 1 where a job cannot be written,
            or another `serve` keeps the directory.
            
            The files are read as it starts, and a change of one by hand is not
            seen before the next start. A file that does not read is not touched,
            and `list` names it.
            """
    )
    
    @Option(help: """
        The directory the jobs are kept in, a file for each. It is made where there is none. Left out, it is `job` in \
        the folder FORGE_STATE names, which a daemon gives to what it starts.
        """)
    var directory: String?
    
    // MARK: - Initializer
    // MARK: - Public
    func run() throws {
        let files = try ReplacedFileDirectory<Ticket>(path: try path(), name: "job")
        var host = WatchingServiceHost(try JobService(files: files))
        
        try host.run()
    }
    
    // MARK: - Private
    private func path() throws -> String {
        if let directory { return directory }
        
        guard let state = StateFolder() else {
            throw ValidationError("There is no folder to keep the jobs in: write --directory, or set FORGE_STATE.")
        }
        
        return state.path(of: "job")
    }
}
