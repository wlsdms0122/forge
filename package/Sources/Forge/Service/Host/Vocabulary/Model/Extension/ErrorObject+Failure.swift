//
//  ErrorObject+Failure.swift
//  Forge
//
//  Created by JSilver on 10/25/26.
//

import Foundation
import Warp

extension ErrorObject {
    // A run's or a step's failure. A failure of the language that Forge does
    // not name goes under the name the language gives it, the one a
    // workflow's `catch` reads, with the details a `catch` reads that JSON can
    // hold.
    init(failure error: any Error, in types: [Name: TypeDeclaration]) {
        guard !(error is any ForgeError), let failure = error as? any Warp.RecoverableFailure else {
            self.init(error)

            return
        }

        let details = Dictionary(
            failure.details.entries.compactMap { key, value in
                (try? ValueBridge.json(value, in: types)).map { json in (ValueBridge.text(key), json) }
            },
            uniquingKeysWith: { first, _ in first }
        )

        self.init(type: failure.type, message: String(describing: error), details: details)
    }
}
