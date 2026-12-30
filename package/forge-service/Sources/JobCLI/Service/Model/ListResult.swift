//
//  ListResult.swift
//  JobCLI
//
//  Created by JSilver on 12/28/26.
//

import Foundation
import Job

struct ListResult: Codable {
    struct Row: Codable {
        private enum CodingKeys: String, CodingKey {
            case id
            case title
            case status
            case parentJob = "parent_job"
            case updatedAt = "updated_at"
            case active
        }
        
        // MARK: - Property
        let id: TicketID
        let title: String
        let status: Status?
        let parentJob: TicketID?
        let updatedAt: Date
        /// The runs that go on it, but for the one that asks.
        let active: [String]
        
        // MARK: - Initializer
        init(_ ticket: Ticket, active: [String]) {
            self.id = ticket.id
            self.title = ticket.title
            self.status = ticket.status
            self.parentJob = ticket.parentJob
            self.updatedAt = ticket.updatedAt
            self.active = active
        }
        
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    let jobs: [Row]
    /// The names of the files that hold no ticket that reads.
    let unreadable: [String]
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
