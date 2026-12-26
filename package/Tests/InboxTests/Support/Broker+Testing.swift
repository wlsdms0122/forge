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
    static func fresh(resuming ledger: Ledger = Ledger()) -> Broker {
        Broker(resuming: ledger, at: Date(timeIntervalSince1970: 0))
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
