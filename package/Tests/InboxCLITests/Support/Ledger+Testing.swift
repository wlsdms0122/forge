//
//  Ledger+Testing.swift
//  InboxCLITests
//
//  Created by JSilver on 12/25/26.
//

import Foundation
@testable import Inbox

extension Ledger {
    /// One question answered and remembered, one left unanswered, one open.
    static func sample(title: String = "Run a command?", body: String? = "git push") throws -> Ledger {
        var ledger = Ledger()
        
        for (index, id) in ["answered", "left", "open"].enumerated() {
            _ = ledger.ask(
                Question(
                    id: id,
                    group: "session",
                    title: title,
                    body: body,
                    choices: [Choice(id: "allow", title: "Allow"), Choice(id: "deny", title: "Deny")],
                    subject: id,
                    from: Sender(runID: "r-1", rootID: "r-1", origin: Origin(kind: "rpc")),
                    askedAt: Date(timeIntervalSince1970: Double(index)),
                    isLeft: false
                )
            )
        }
        
        try ledger.answer(
            "answered",
            with: Answer(choice: "allow"),
            remember: true,
            from: Sender(runID: "", rootID: nil, origin: Origin(kind: "rpc")),
            at: Date(timeIntervalSince1970: 60)
        )
        ledger.withdraw("left", at: Date(timeIntervalSince1970: 120))
        
        return ledger
    }
    
    /// Two questions that were left, one answered and one open.
    static func left() throws -> Ledger {
        var ledger = Ledger()
        
        for id in ["kept", "open"] {
            ledger.ask(
                Question(
                    id: id,
                    group: "night",
                    title: "Which?",
                    body: nil,
                    choices: [],
                    subject: nil,
                    from: Sender(runID: "r-1", rootID: "r-1", origin: Origin(kind: "rpc")),
                    askedAt: Date(timeIntervalSince1970: 0),
                    isLeft: true
                )
            )
        }
        
        try ledger.answer(
            "kept",
            with: Answer(text: "this"),
            remember: false,
            from: Sender(runID: "", rootID: nil, origin: Origin(kind: "rpc")),
            at: Date(timeIntervalSince1970: 60)
        )
        
        return ledger
    }
}
