//
//  JSONValue+LoadFailure.swift
//  ForgeCLI
//
//  Created by JSilver on 12/24/26.
//

import Foundation
import Forge

extension JSONValue {
    // Names on stderr each file a listing left out as it did not load.
    func reportLoadFailures() {
        for failure in self["failures"]?.arrayValue ?? [] {
            let path = failure["path"]?.stringValue ?? "?"
            let reason = failure["reason"]?.stringValue ?? "?"

            FileHandle.standardError.write(line: "forge: \(path) did not load: \(reason)")
        }
    }
}
