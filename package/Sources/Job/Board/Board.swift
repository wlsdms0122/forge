//
//  Board.swift
//  Job
//
//  Created by JSilver on 12/28/26.
//

import Foundation

/// The tickets there are. What a caller writes on one is all kept or none of
/// it, and touches no other ticket.
public struct Board {
    // MARK: - Property
    private var tickets: [TicketID: Ticket]
    /// The names of the files that hold no ticket that reads.
    public let unreadable: [String]
    /// The tickets each run that goes took up.
    private var active: [String: Set<TicketID>] = [:]
    
    // MARK: - Initializer
    public init(resuming tickets: [Ticket], unreadable: [String]) {
        self.tickets = Dictionary(tickets.map { ticket in (ticket.id, ticket) }) { first, _ in first }
        self.unreadable = unreadable.sorted()
        
        for ticket in tickets {
            for run in ticket.activeRuns { active[run, default: []].insert(ticket.id) }
        }
    }
    
    // MARK: - Public
    public mutating func create(
        _ draft: TicketDraft,
        by author: Author,
        at now: Date
    ) throws(Refusal) -> Ticket {
        let id = draft.id ?? unusedID()
        
        guard !holds(id) else { throw .taken(id) }
        
        // As the parent spells its id, which the draft may write in another case.
        let parentJob = try draft.parentJob.map { parent throws(Refusal) in try ticket(parent).id }
        let ticket = try Ticket(draft, id: id, parentJob: parentJob, by: author, at: now)
        
        tickets[id] = ticket
        
        return ticket
    }
    
    public mutating func update(
        _ change: TicketChange,
        by author: Author,
        at now: Date
    ) throws(Refusal) -> Ticket {
        var ticket = try ticket(change.id)
        
        try ticket.apply(change, by: author, at: now)
        
        tickets[ticket.id] = ticket
        for run in ticket.activeRuns { active[run, default: []].insert(ticket.id) }
        
        return ticket
    }
    
    /// Refused while the ticket has children, so that a parent is always there.
    public mutating func delete(_ id: TicketID) throws(Refusal) -> Ticket {
        let ticket = try ticket(id)
        let children = children(of: id)
        
        guard children.isEmpty else { throw .hasChildren(id, children.map(\.id)) }
        
        tickets[id] = nil
        for run in ticket.activeRuns {
            active[run]?.remove(id)
            if active[run]?.isEmpty == true { active[run] = nil }
        }
        
        return ticket
    }
    
    public func ticket(_ id: TicketID) throws(Refusal) -> Ticket {
        if let ticket = tickets[id] { return ticket }
        
        throw holds(id) ? .unreadable(id) : .missing(id)
    }
    
    /// In the order they were made.
    public func children(of id: TicketID) -> [Ticket] {
        tickets.values
            .filter { ticket in ticket.parentJob == id }
            .sorted { left, right in
                (left.createdAt, left.id.description) < (right.createdAt, right.id.description)
            }
    }
    
    /// The one last updated first.
    public func list(_ filter: TicketFilter) -> [Ticket] {
        tickets.values
            .filter(filter.passes)
            .sorted { left, right in
                (left.updatedAt, left.id.description) > (right.updatedAt, right.id.description)
            }
    }
    
    /// The runs that took the ticket up and go. To a run, its own does not count.
    public func activeRuns(of ticket: Ticket, seenFrom run: String?) -> [String] {
        ticket.activeRuns.filter { active in active != run }
    }
    
    /// Whether a run other than the one that asks goes on any ticket.
    public func hasActiveRuns(seenFrom run: String?) -> Bool {
        active.keys.contains { active in active != run }
    }
    
    /// A run is over. Answers the tickets that say so now.
    public mutating func end(_ run: String, as outcome: Outcome) -> [Ticket] {
        let ids = active.removeValue(forKey: run) ?? []
        
        for id in ids { tickets[id]?.end(run, as: outcome) }
        
        return ids.compactMap { id in tickets[id] }
    }
    
    /// Ends every run that does not go: as `ended` says, or as nobody knows.
    /// Answers the tickets that say so now.
    public mutating func settle(going: Set<String>, ended: [String: Outcome]) -> [Ticket] {
        var changed: Set<TicketID> = []
        
        for run in active.keys where !going.contains(run) {
            changed.formUnion(end(run, as: ended[run] ?? .unknown).map(\.id))
        }
        
        return changed.compactMap { id in tickets[id] }
    }
    
    // MARK: - Private
    private func holds(_ id: TicketID) -> Bool {
        tickets[id] != nil || unreadable.contains { name in TicketID(name) == id }
    }
    
    private func unusedID() -> TicketID {
        while true {
            let id = TicketID.random()
            
            if !holds(id) { return id }
        }
    }
}
