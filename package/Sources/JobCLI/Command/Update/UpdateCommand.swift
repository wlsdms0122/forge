//
//  UpdateCommand.swift
//  JobCLI
//
//  Created by JSilver on 12/28/26.
//

import ArgumentParser
import Job

struct UpdateCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "update",
        abstract: "Write on a ticket: a comment, the brief, a reference, an item of the plan, the status.",
        discussion: """
            What is left out stays as it is. All of one update is written, or none
            of it. A run that updates a ticket takes it up.
            
            EXAMPLE
                forge-job update <id> --item 2 --item-status done \\
                    --note "the build passed"
            """
    )
    
    @Argument(help: "The id of the ticket.")
    var id: TicketID
    
    @Option(help: "Add a comment: what was done and why, and where it stands.")
    var note: String?
    
    @Option(help: "Put another brief in place of the one there is.")
    var brief: String?
    
    @Option(name: .customLong("ref"), help: "Add something to read for the work: an id, a path, an address.")
    var reference: String?
    
    @Option(name: .customLong("ref-note"), help: "Why --ref is worth reading.")
    var referenceNote: String?
    
    @Option(help: "The number of an item of the plan. Where there is none, it is added.")
    var item: Int?
    
    @Option(name: .customLong("item-desc"), help: "What --item is. A new one needs it.")
    var itemDescription: String?
    
    @Option(name: .customLong("item-status"), help: "How far --item has come.")
    var itemStatus: Status?
    
    @Option(help: "How far the ticket has come.")
    var status: Status?
    
    @Flag(help: "Print what the service answered, as JSON.")
    var json = false
    
    // MARK: - Initializer
    // MARK: - Lifecycle
    func validate() throws {
        guard referenceNote == nil || reference != nil else { throw ValidationError("--ref-note goes with --ref") }
        
        guard (itemDescription == nil && itemStatus == nil) || item != nil else {
            throw ValidationError("--item-desc and --item-status go with --item")
        }
    }
    
    // MARK: - Public
    func run() throws {
        try ServiceAnswer(to: .update(TicketChange(
            id: id,
            note: note,
            brief: brief,
            reference: reference.map { address in Reference(address: address, note: referenceNote) },
            item: item.map { item in PlanItemChange(id: item, description: itemDescription, status: itemStatus) },
            status: status
        )))
        .print(asJSON: json) { (result: ChangeResult) in JobReport().text(of: result) }
    }
    
    // MARK: - Private
}
