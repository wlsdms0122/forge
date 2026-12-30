//
//  SessionHolderLabel.swift
//  ForgeCLI
//
//  Created by JSilver on 12/9/26.
//

import Foundation
import Forge

/// Who holds a session in a few words, read from a session row: the run of
/// the invoke, or the process that holds it from outside the daemon.
struct SessionHolderLabel {
    // MARK: - Property
    let text: String

    // MARK: - Initializer
    init?(_ session: JSONValue) {
        guard let holder = session["holder"] else { return nil }

        switch holder["kind"]?.stringValue {
        case "invoke":
            text = holder["run_id"]?.stringValue.map { runID in "invoke \(runID)" } ?? "invoke"

        case "hold":
            let pid = holder["pid"]?.intValue.map(String.init) ?? "?"
            let command = holder["command"]?.stringValue ?? ""

            text = command.isEmpty ? "pid \(pid)" : "pid \(pid) \(command)"

        default:
            return nil
        }
    }

    // MARK: - Public
    // MARK: - Private
}
