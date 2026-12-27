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
    public let ref: String?
    public let parentJob: TicketID?
    
    // MARK: - Initializer
    public init(status: Status? = nil, ref: String? = nil, parentJob: TicketID? = nil) {
        self.status = status
        self.ref = ref
        self.parentJob = parentJob
    }
    
    // MARK: - Public
    func passes(_ ticket: Ticket) -> Bool {
        (status == nil || ticket.status == status)
            && (ref == nil || ticket.refs.contains { reference in reference.ref == ref })
            && (parentJob == nil || ticket.parentJob == parentJob)
    }
    
    // MARK: - Private
}
