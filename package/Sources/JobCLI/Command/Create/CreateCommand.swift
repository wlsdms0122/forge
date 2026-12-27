//
//  CreateCommand.swift
//  JobCLI
//
//  Created by JSilver on 12/28/26.
//

import ArgumentParser
import Job

struct CreateCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "create",
        abstract: "Create a ticket, and print its id.",
        discussion: """
            Write the brief so that whoever picks the ticket up needs nothing else
            to begin: the goal, the background, the constraints.
            
            EXAMPLE
                forge-job create --title "refactor X" --status todo \\
                    --brief "Goal: ... . Background: ... . Constraints: ..." \\
                    --refs '[{"ref":"sandbox/backend/x","note":"target repo"}]' \\
                    --plan '["step one", {"desc":"step two","status":"doing"}]'
            """
    )
    
    @Option(help: "What the work is, in a line.")
    var title: String
    
    @Option(help: "What is to be done.")
    var brief: String?
    
    @Option(name: .customLong("refs"), help: "What to read for it, a JSON array: [{\"ref\":\"id|path|url\",\"note\":\"why\"}] or [\"ref\", ...].")
    var references: String?
    
    @Option(help: "The steps, a JSON array: [{\"id\"?:int,\"desc\":\"...\",\"status\"?:\"...\"}] or [\"desc\", ...]. An item without an id gets the next number.")
    var plan: String?
    
    @Option(name: .customLong("parent-job"), help: "The id of the ticket this one is a part of.")
    var parentJob: TicketID?
    
    @Option(help: "How far it has come.")
    var status: Status?
    
    @Option(help: "The id. One is made where it is left out.")
    var id: TicketID?
    
    @Flag(help: "Print what the service answered, as JSON.")
    var json = false
    
    // MARK: - Initializer
    // MARK: - Public
    func run() throws {
        let references = try references.map { text in
            try JSONArgument<[ReferenceParameter]>(text, of: "--refs").value.map(\.value)
        }
        let plan = try plan.map { text in
            try JSONArgument<[PlanItemParameter]>(text, of: "--plan").value.map(\.value)
        }
        let draft = TicketDraft(
            id: id,
            title: title,
            status: status,
            brief: brief ?? "",
            references: references ?? [],
            plan: plan ?? [],
            parentJob: parentJob
        )
        
        try ServiceAnswer(to: .create(draft)).print(asJSON: json) { (result: ChangeResult) in
            result.id.description
        }
    }
    
    // MARK: - Private
}
