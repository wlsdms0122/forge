//
//  TicketID+ExpressibleByArgument.swift
//  JobCLI
//
//  Created by JSilver on 12/28/26.
//

import ArgumentParser
import Job

extension TicketID: ExpressibleByArgument {
    public init?(argument: String) {
        self.init(argument)
    }
}
