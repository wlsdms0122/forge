//
//  Refusal.swift
//  Job
//
//  Created by JSilver on 12/28/26.
//

/// Why nothing was done. A refused request changes no ticket.
public enum Refusal: Error, Equatable, CustomStringConvertible {
    case blank(String)
    case taken(TicketID)
    case missing(TicketID)
    case unreadable(TicketID)
    case hasChildren(TicketID, [TicketID])
    case itemBelowOne(Int)
    case itemTwice(Int)
    case noNumberLeft
    case newItemWithoutDescription(Int)
    
    // MARK: - Property
    public var description: String {
        switch self {
        case let .blank(field):
            "'\(field)' is empty"
        
        case let .taken(id):
            "there is a job '\(id)' already"
        
        case let .missing(id):
            "there is no job '\(id)'"
        
        case let .unreadable(id):
            "the file of the job '\(id)' does not read: mend it or take it away, and restart the service"
        
        case let .hasChildren(id, children):
            "the job '\(id)' has children, delete them first: \(children.map(\.description).joined(separator: ", "))"
        
        case let .itemBelowOne(id):
            "the items of a plan are numbered from 1, and not \(id)"
        
        case let .itemTwice(id):
            "two items of the plan are numbered \(id)"
        
        case .noNumberLeft:
            "there is no number after the highest of the plan's items"
        
        case let .newItemWithoutDescription(id):
            "the plan has no item \(id), and a new one needs a 'desc'"
        }
    }
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
