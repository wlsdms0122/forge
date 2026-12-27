//
//  TicketFilter.swift
//  Job
//
//  Created by JSilver on 12/28/26.
//

/// Which tickets are listed: those that have all it writes.
public struct TicketFilter: Equatable, Sendable {
    // MARK: - Property
    public let status: Status?
    public let address: String?
    public let parentJob: TicketID?
    
    // MARK: - Initializer
    public init(status: Status? = nil, address: String? = nil, parentJob: TicketID? = nil) {
        self.status = status
        self.address = address
        self.parentJob = parentJob
    }
    
    // MARK: - Public
    func passes(_ ticket: Ticket) -> Bool {
        (status == nil || ticket.status == status)
            && (address == nil || ticket.references.contains { reference in reference.address == address })
            && (parentJob == nil || ticket.parentJob == parentJob)
    }
    
    // MARK: - Private
}
