//
//  Broker+Testing.swift
//  InboxTests
//
//  Created by JSilver on 12/25/26.
//

import Foundation
@testable import Inbox

extension Broker {
    /// A new broker, or one that takes up a ledger, at the start of the epoch.
    static func fresh(
        resuming ledger: Ledger = Ledger(),
        at now: Date = Date(timeIntervalSince1970: 0),
        size: @escaping @Sendable (AnsweredQuestion) -> Int = { _ in 1 }
    ) -> Broker {
        Broker(resuming: ledger, at: now, size: size)
    }
    
    /// Asks, and names the question it opened.
    mutating func open(
        _ parameters: AskRequest = .permission(),
        as call: String = "ask",
        from sender: Sender = .run("r-asker", root: "r-root")
    ) -> Question.ID {
        _ = take(.ask(parameters), as: call, from: sender, at: Date(timeIntervalSince1970: 1))
        
        return ledger.open.last?.id ?? "none"
    }
    
    /// Leaves a question, and names it.
    mutating func leave(
        _ title: String,
        group: String = "night",
        subject: String? = nil,
        from sender: Sender = .run("r-asker", root: "r-root")
    ) -> Question.ID {
        let request = LeaveRequest(
            title: title,
            choices: [Choice(id: "yes", title: "Yes"), Choice(id: "no", title: "No")],
            group: group,
            subject: subject
        )
        let replies = take(.leave(request), as: "leave", from: sender, at: Date(timeIntervalSince1970: 1))
        
        guard case let .left(id) = replies.first?.content else { return "none" }
        
        return id
    }
    
    /// Takes, and names the titles of what was given and how many still wait.
    mutating func taken(
        _ group: String = "night",
        as call: String = "take",
        from sender: Sender = .run("r-reader", root: "r-root")
    ) -> (titles: [String], remaining: Int)? {
        let replies = take(
            .take(TakeRequest(group: group)),
            as: call,
            from: sender,
            at: Date(timeIntervalSince1970: 3)
        )
        
        guard case let .answers(entries, remaining) = replies.first?.content else { return nil }
        
        return (entries.map(\.question.title), remaining)
    }
    
    mutating func answer(
        _ id: Question.ID,
        _ answer: Answer,
        remember: Bool = false,
        as call: String = "answer",
        from sender: Sender = .person
    ) -> [Reply] {
        take(
            .answer(AnswerRequest(id: id, answer: answer, remember: remember)),
            as: call,
            from: sender,
            at: Date(timeIntervalSince1970: 2)
        )
    }
}
