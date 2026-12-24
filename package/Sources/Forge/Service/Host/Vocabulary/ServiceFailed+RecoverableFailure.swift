//
//  ServiceFailed+RecoverableFailure.swift
//  Forge
//
//  Created by JSilver on 12/24/26.
//

import Foundation
import Warp

// A service that answered with an error is a failure a workflow's catch may take.
extension ServiceFailed: Warp.RecoverableFailure {
    static let type = "service_failed"

    var type: String { Self.type }
}
