//
//  Caller+Testing.swift
//  MailboxTests
//
//  Created by JSilver on 12/26/26.
//

@testable import Mailbox

extension Caller {
    static func run(_ run: String, root: String) -> Caller {
        Caller(run: run, root: root, origin: Origin(kind: "workflow", id: root))
    }
}
