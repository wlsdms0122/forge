//
//  JobService.swift
//  JobCLI
//
//  Created by JSilver on 12/28/26.
//

import ForgeService
import Foundation
import Job

/// The board as a service of forge. A change is in the file of its ticket
/// before anyone hears of it.
struct JobService: RunWatching {
    // MARK: - Property
    static let name = "job"
    static let schema = ServiceSchema.text
    
    private let files: ReplacedFileDirectory<Ticket>
    private let now: () -> Date
    private var board: Board
    
    // MARK: - Initializer
    init(
        files: ReplacedFileDirectory<Ticket>,
        now: @escaping () -> Date = { Date() }
    ) throws {
        let kept = try files.read()
        // A file is found by the id of its ticket, so one of another name is not that ticket's.
        let tickets = kept.values.filter { name, ticket in ticket.id.description == name }
        
        self.files = files
        self.now = now
        self.board = Board(
            resuming: Array(tickets.values),
            unreadable: kept.unreadable + kept.values.keys.filter { name in tickets[name] == nil }
        )
    }
    
    // MARK: - Public
    mutating func take(
        _ request: JobCLI.Request,
        as call: String,
        from sender: ForgeService.Sender
    ) throws -> [Reply] {
        let run = sender.runID.isEmpty ? nil : sender.runID
        let author = Author(principal: sender.principal, run: run)
        
        do {
            return [Reply(to: [call], result: try answer(to: request, from: author))]
        } catch let refusal as Refusal {
            return [Reply(to: [call], error: refusal.description)]
        }
    }
    
    /// Nobody is kept waiting, so there is nothing to give up.
    mutating func cancel(_ call: String) throws -> [Reply] { [] }
    
    func tellsOfRuns(_ request: JobCLI.Request, to sender: ForgeService.Sender) -> Bool {
        switch request {
        case let .show(reference):
            guard let ticket = try? board.ticket(reference.id) else { return false }
            
            return !board.activeRuns(of: ticket, seenFrom: sender.runID).isEmpty
        
        case .list:
            return board.hasActiveRuns(seenFrom: sender.runID)
        
        case .create, .update, .delete:
            return false
        }
    }
    
    mutating func settle(_ runs: [Run]) throws {
        let ended = runs.compactMap { run in run.end.map { end in (run.id, Outcome(end)) } }
        let going = runs.filter { run in run.end == nil }.map(\.id)
        
        try keep(board.settle(
            going: Set(going),
            ended: Dictionary(ended) { _, last in last }
        ))
    }
    
    mutating func end(_ run: Run) throws {
        guard let end = run.end else { return }
        
        try keep(board.end(run.id, as: Outcome(end)))
    }
    
    // MARK: - Private
    private mutating func answer(to request: JobCLI.Request, from author: Author) throws -> any Encodable {
        switch request {
        case let .create(draft):
            let ticket = try board.create(draft, by: author, at: now())
            
            try keep([ticket])
            
            return ChangeResult(ticket)
        
        case let .show(reference):
            let ticket = try board.ticket(reference.id)
            
            return ShowResult(
                ticket,
                active: board.activeRuns(of: ticket, seenFrom: author.run),
                children: board.children(of: ticket.id)
            )
        
        case let .list(filter):
            return ListResult(
                jobs: board.list(filter).map { ticket in
                    ListResult.Row(ticket, active: board.activeRuns(of: ticket, seenFrom: author.run))
                },
                unreadable: board.unreadable
            )
        
        case let .update(change):
            let ticket = try board.update(change, by: author, at: now())
            
            try keep([ticket])
            
            return ChangeResult(ticket)
        
        case let .delete(reference):
            let ticket = try board.delete(reference.id)
            
            try files.remove(ticket.id.description)
            
            return [String: String]()
        }
    }
    
    private func keep(_ tickets: [Ticket]) throws {
        for ticket in tickets { try files.write(ticket, as: ticket.id.description) }
    }
}
