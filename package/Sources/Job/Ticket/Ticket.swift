//
//  Ticket.swift
//  Job
//
//  Created by JSilver on 12/28/26.
//

import Foundation

/// The record of one piece of work, which outlives the sessions that do it:
/// what is to be done, how far it has come, and who did what.
public struct Ticket: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case status
        case brief
        case references = "refs"
        case plan
        case parentJob = "parent_job"
        case comments
        case runs
        case createdAt = "created_at"
        case createdBy = "created_by"
        case updatedAt = "updated_at"
        case updatedBy = "updated_by"
    }
    
    // MARK: - Property
    public let id: TicketID
    public let title: String
    public private(set) var status: Status?
    public private(set) var brief: String
    public private(set) var references: [Reference]
    public private(set) var plan: [PlanItem]
    /// The ticket this one is a part of.
    public let parentJob: TicketID?
    public private(set) var comments: [Comment]
    /// In the order they took it up.
    public private(set) var runs: [RunRecord]
    public let createdAt: Date
    public let createdBy: Author
    public private(set) var updatedAt: Date
    public private(set) var updatedBy: Author
    
    var activeRuns: [String] {
        runs.filter { record in record.result == nil }.map(\.run)
    }
    
    // MARK: - Initializer
    init(_ draft: TicketDraft, id: TicketID, by author: Author, at now: Date) throws(Refusal) {
        guard !draft.title.isBlank else { throw .blank("title") }
        
        self.id = id
        self.title = draft.title
        self.status = draft.status
        self.brief = draft.brief
        self.references = draft.references
        self.plan = try Self.numbered(draft.plan)
        self.parentJob = draft.parentJob
        self.comments = []
        self.runs = []
        self.createdAt = now
        self.createdBy = author
        self.updatedAt = now
        self.updatedBy = author
        
        guard !references.contains(where: { reference in reference.address.isBlank }) else { throw .blank("ref") }
    }
    
    // MARK: - Public
    /// The run that asks for the change takes the ticket up by it.
    mutating func apply(_ change: TicketChange, by author: Author, at now: Date) throws(Refusal) {
        if let reference = change.reference { try add(reference) }
        if let item = change.item { try set(item) }
        if let note = change.note { comments.append(Comment(ts: now, by: author, note: note)) }
        if let brief = change.brief { self.brief = brief }
        if let status = change.status { self.status = status }
        
        if let run = author.run, !runs.contains(where: { record in record.run == run }) {
            runs.append(RunRecord(run: run, attachedAt: now))
        }
        
        updatedAt = now
        updatedBy = author
    }
    
    /// It is no change of the ticket: who updated it last stays.
    mutating func end(_ run: String, as outcome: Outcome) {
        guard let index = runs.firstIndex(where: { record in record.run == run && record.result == nil }) else {
            return
        }
        
        runs[index].end(as: outcome)
    }
    
    // MARK: - Private
    private static func numbered(_ drafts: [PlanItemDraft]) throws(Refusal) -> [PlanItem] {
        var taken: Set<Int> = []
        
        for id in drafts.compactMap(\.id) {
            guard id >= 1 else { throw .itemBelowOne(id) }
            guard taken.insert(id).inserted else { throw .itemTwice(id) }
        }
        
        var highest = taken.max() ?? 0
        var items: [PlanItem] = []
        
        for draft in drafts {
            guard !draft.description.isBlank else { throw .blank("desc") }
            
            if draft.id == nil {
                guard highest < .max else { throw .noNumberLeft }
                
                highest += 1
            }
            
            items.append(PlanItem(id: draft.id ?? highest, description: draft.description, status: draft.status))
        }
        
        return items
    }
    
    /// A reference the ticket has already is not added twice.
    private mutating func add(_ reference: Reference) throws(Refusal) {
        guard !reference.address.isBlank else { throw .blank("ref") }
        
        guard let index = references.firstIndex(where: { known in known.address == reference.address }) else {
            references.append(reference)
            
            return
        }
        
        if let note = reference.note { references[index].note = note }
    }
    
    private mutating func set(_ change: PlanItemChange) throws(Refusal) {
        guard change.id >= 1 else { throw .itemBelowOne(change.id) }
        guard change.description.map({ description in !description.isBlank }) ?? true else { throw .blank("desc") }
        
        guard let index = plan.firstIndex(where: { item in item.id == change.id }) else {
            guard let description = change.description else { throw .newItemWithoutDescription(change.id) }
            
            plan.append(PlanItem(id: change.id, description: description, status: change.status))
            
            return
        }
        
        if let description = change.description { plan[index].description = description }
        if let status = change.status { plan[index].status = status }
    }
}
