//
//  ToolStatus+Value.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation
import Warp

extension ToolStatus {
    // The case of `Forge.ToolStatus`. A value of an enum carries its case's spelling.
    var value: Warp.Value {
        get throws {
            let fields: [(name: Warp.Name, value: Warp.Value)] = []

            return try Value.holding(fields, named: try Warp.Name("\(ForgeVocabulary.toolStatusType).\(rawValue)"))
        }
    }
}
