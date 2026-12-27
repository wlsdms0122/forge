//
//  Status.swift
//  Job
//
//  Created by JSilver on 12/28/26.
//

/// How far a ticket, or an item of its plan, has come.
public enum Status: String, Codable, CaseIterable, Sendable {
    case todo
    case doing
    /// It waits for an answer from outside those who do it, or for another ticket.
    case blocked
    case done
    /// It is given up.
    case dropped
}
