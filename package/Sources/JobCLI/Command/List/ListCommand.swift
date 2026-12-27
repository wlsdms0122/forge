//
//  ListCommand.swift
//  JobCLI
//
//  Created by JSilver on 12/28/26.
//

import ArgumentParser
import Job

struct ListCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "list",
        abstract: "List the tickets, the one last updated first."
    )
    
    @Option(help: "Only those of this status.")
    var status: Status?
    
    @Option(name: .customLong("ref"), help: "Only those that refer to this.")
    var address: String?
    
    @Option(name: .customLong("parent-job"), help: "Only the parts of the ticket of this id.")
    var parentJob: TicketID?
    
    @Flag(help: "Print what the service answered, as JSON.")
    var json = false
    
    // MARK: - Initializer
    // MARK: - Public
    func run() throws {
        try ServiceAnswer(to: .list(TicketFilter(status: status, address: address, parentJob: parentJob)))
            .print(asJSON: json) { (result: ListResult) in JobReport().text(of: result) }
    }
    
    // MARK: - Private
}
