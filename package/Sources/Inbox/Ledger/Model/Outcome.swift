//
//  Outcome.swift
//  Inbox
//
//  Created by JSilver on 12/25/26.
//

/// How a question was closed.
public enum Outcome: Equatable, Sendable {
    /// `remembered` where the answer was given to an earlier question of the
    /// same subject, and `from` is who gave it then.
    case answered(Answer, from: Sender, remembered: Bool)
    case unanswered
}
