//
//  Enablement.swift
//  Forge
//
//  Created by JSilver on 12/24/26.
//

import Foundation

// What the enabled ledger holds of one schedule: the workflow it was enabled
// against, and when, where it was not at its creation. An entry that is the
// workflow alone reads as one without the time.
struct Enablement: Sendable, Equatable {
    // MARK: - Property
    let workflow: String
    let enabledAt: Date?

    var json: [String: String] {
        var object = ["workflow": workflow]
        object["enabled_at"] = enabledAt.map(ISO8601.string)

        return object
    }

    // MARK: - Initializer
    init(workflow: String, enabledAt: Date?) {
        self.workflow = workflow
        self.enabledAt = enabledAt
    }

    init?(json: Any) {
        if let workflow = json as? String {
            self.init(workflow: workflow, enabledAt: nil)

            return
        }

        guard let object = json as? [String: String], let workflow = object["workflow"] else { return nil }

        self.init(workflow: workflow, enabledAt: object["enabled_at"].flatMap(ISO8601.parse))
    }

    // MARK: - Public
    // MARK: - Private
}
