//
//  Outcome+Run.swift
//  JobCLI
//
//  Created by JSilver on 12/28/26.
//

import ForgeService
import Job

extension Outcome {
    init(_ end: Run.End) {
        guard let failure = end.failure else {
            self = .returned(at: end.date)
            
            return
        }
        
        self = .failed(at: end.date, RunFailure(type: failure.type, message: failure.message))
    }
}
