//
//  TicketChange.swift
//  Job
//
//  Created by JSilver on 12/28/26.
//

/// What an update writes on a ticket. What is nil stays as it is.
public struct TicketChange: Equatable, Sendable {
    // MARK: - Property
    public let id: TicketID
    public let note: String?
    public let brief: String?
    public let reference: Reference?
    public let item: PlanItemChange?
    public let status: Status?
    
    // MARK: - Initializer
    public init(
        id: TicketID,
        note: String? = nil,
        brief: String? = nil,
        reference: Reference? = nil,
        item: PlanItemChange? = nil,
        status: Status? = nil
    ) {
        self.id = id
        self.note = note
        self.brief = brief
        self.reference = reference
        self.item = item
        self.status = status
    }
    
    // MARK: - Public
    // MARK: - Private
}
