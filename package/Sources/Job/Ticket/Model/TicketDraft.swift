//
//  TicketDraft.swift
//  Job
//
//  Created by JSilver on 12/28/26.
//

/// What a ticket is made of.
public struct TicketDraft: Equatable, Sendable {
    // MARK: - Property
    /// One is made where it is nil.
    public let id: TicketID?
    public let title: String
    public let status: Status?
    public let brief: String
    public let references: [Reference]
    public let plan: [PlanItemDraft]
    public let parentJob: TicketID?
    
    // MARK: - Initializer
    public init(
        id: TicketID? = nil,
        title: String,
        status: Status? = nil,
        brief: String = "",
        references: [Reference] = [],
        plan: [PlanItemDraft] = [],
        parentJob: TicketID? = nil
    ) {
        self.id = id
        self.title = title
        self.status = status
        self.brief = brief
        self.references = references
        self.plan = plan
        self.parentJob = parentJob
    }
    
    // MARK: - Public
    // MARK: - Private
}
