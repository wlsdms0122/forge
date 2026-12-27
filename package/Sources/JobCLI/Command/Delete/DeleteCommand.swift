//
//  DeleteCommand.swift
//  JobCLI
//
//  Created by JSilver on 12/28/26.
//

import ArgumentParser
import Job

struct DeleteCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "delete",
        abstract: "Delete a job, once what came of it has been looked at.",
        discussion: """
            A job stays until it is deleted, whatever its status. One that has
            children is not deleted before them.
            """
    )
    
    @Argument(help: "The id of the job.")
    var id: TicketID
    
    @Flag(help: "Print what the service answered, as JSON.")
    var json = false
    
    // MARK: - Initializer
    // MARK: - Public
    func run() throws {
        try ServiceAnswer(to: .delete(TicketReference(id: id)))
            .print(asJSON: json) { (_: [String: String]) in "deleted \(id)" }
    }
    
    // MARK: - Private
}
