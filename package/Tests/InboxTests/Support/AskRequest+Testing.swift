//
//  AskRequest+Testing.swift
//  InboxTests
//
//  Created by JSilver on 12/25/26.
//

@testable import Inbox

extension AskRequest {
    static func permission(
        choices: [String] = ["allow", "deny"],
        group: String? = "session",
        subject: String? = "git push"
    ) -> AskRequest {
        AskRequest(
            title: "Run a command?",
            body: "git push",
            choices: choices.map { id in Choice(id: id, title: id.capitalized) },
            group: group,
            subject: subject
        )
    }
}
