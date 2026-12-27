//
//  TicketID+Literal.swift
//  JobTests
//
//  Created by JSilver on 12/28/26.
//

@testable import Job

extension TicketID: ExpressibleByStringLiteral {
    public init(stringLiteral text: String) {
        self = TicketID(text)!
    }
}
