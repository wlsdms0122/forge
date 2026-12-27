//
//  ShowResult.swift
//  JobCLI
//
//  Created by JSilver on 12/28/26.
//

import Job

struct ShowResult: Codable {
    struct Child: Codable {
        // MARK: - Property
        let id: TicketID
        let title: String
        let status: Status?
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    let job: Ticket
    /// The runs that go on it, but for the one that asks.
    let active: [String]
    let children: [Child]
    
    // MARK: - Initializer
    init(_ ticket: Ticket, active: [String], children: [Ticket]) {
        self.job = ticket
        self.active = active
        self.children = children.map { child in
            Child(id: child.id, title: child.title, status: child.status)
        }
    }
    
    // MARK: - Public
    // MARK: - Private
}
