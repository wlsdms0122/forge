//
//  ShowCommand.swift
//  JobCLI
//
//  Created by JSilver on 12/28/26.
//

import ArgumentParser
import Job

struct ShowCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "show",
        abstract: "Show a job in full, the runs that go on it and its children."
    )
    
    @Argument(help: "The id of the job.")
    var id: TicketID
    
    @Flag(help: "Print what the service answered, as JSON.")
    var json = false
    
    // MARK: - Initializer
    // MARK: - Public
    func run() throws {
        try ServiceAnswer(to: .show(TicketReference(id: id)))
            .print(asJSON: json) { (result: ShowResult) in JobReport().text(of: result) }
    }
    
    // MARK: - Private
}
