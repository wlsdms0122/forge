//
//  Sender+Testing.swift
//  InboxTests
//
//  Created by JSilver on 12/25/26.
//

@testable import Inbox

extension Sender {
    /// A person at a terminal, whom no run stands behind.
    static let person = Sender(runID: "", rootID: nil, origin: Origin(kind: "rpc"))
    
    static func run(_ runID: String, root rootID: String) -> Sender {
        Sender(runID: runID, rootID: rootID, origin: Origin(kind: "workflow", id: rootID))
    }
}
