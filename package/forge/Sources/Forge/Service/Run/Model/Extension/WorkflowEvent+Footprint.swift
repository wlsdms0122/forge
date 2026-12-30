//
//  WorkflowEvent+Footprint.swift
//  Forge
//
//  Created by JSilver on 12/28/26.
//

import Foundation

extension WorkflowEvent {
    /// About how many bytes of memory the event takes.
    var footprint: Int {
        let texts = [runID, workflowName, stepID, text, status, errorType, errorMessage, action]
        let objects = [inputs, tool, parameters]
        
        return MemoryLayout<Self>.stride
            + texts.reduce(0) { total, text in total + (text?.utf8.count ?? 0) }
            + objects.reduce(0) { total, object in total + (object.map(JSONValue.object)?.footprint ?? 0) }
            + (output?.footprint ?? 0)
    }
}
