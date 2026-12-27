//
//  Board+Testing.swift
//  JobTests
//
//  Created by JSilver on 12/28/26.
//

import Foundation
@testable import Job

extension Board {
    /// A board with nothing on it.
    static var empty: Board { Board(resuming: [], unreadable: []) }
    
    /// Makes a ticket of the id and answers it.
    @discardableResult
    mutating func make(
        _ id: TicketID,
        plan: [PlanItemDraft] = [],
        refs: [Reference] = [],
        parent: TicketID? = nil,
        at time: Double = 0
    ) throws -> Ticket {
        try create(
            TicketDraft(id: id, title: "t", refs: refs, plan: plan, parentJob: parent),
            by: .person,
            at: Date(timeIntervalSince1970: time)
        )
    }
}

extension Author {
    static let person = Author(principal: "admin", run: nil)
    
    static func run(_ id: String) -> Author {
        Author(principal: "workflow:a.yaml", run: id)
    }
}

extension Date {
    static let start = Date(timeIntervalSince1970: 0)
}

extension TicketID: ExpressibleByStringLiteral {
    public init(stringLiteral text: String) {
        self = TicketID(text)!
    }
}
