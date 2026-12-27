//
//  ChangeResult.swift
//  JobCLI
//
//  Created by JSilver on 12/28/26.
//

import Job

struct ChangeResult: Codable {
    // MARK: - Property
    let id: TicketID
    let status: Status?
    
    // MARK: - Initializer
    init(_ ticket: Ticket) {
        self.id = ticket.id
        self.status = ticket.status
    }
    
    // MARK: - Public
    // MARK: - Private
}
