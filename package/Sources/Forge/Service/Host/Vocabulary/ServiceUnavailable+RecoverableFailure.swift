//
//  ServiceUnavailable+RecoverableFailure.swift
//  Forge
//
//  Created by JSilver on 12/24/26.
//

import Foundation
import Warp

// A service that is not there to answer is a failure a workflow's catch may take.
extension ServiceUnavailable: Warp.RecoverableFailure {
    static let type = "service_unavailable"

    var type: String { Self.type }
}
