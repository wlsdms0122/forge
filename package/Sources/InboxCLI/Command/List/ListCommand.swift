//
//  ListCommand.swift
//  InboxCLI
//
//  Created by JSilver on 12/25/26.
//

import ArgumentParser
import ForgeService
import Foundation
import Inbox

struct ListCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "list",
        abstract: "Show the answers remembered or not taken yet, and the questions lately closed or open."
    )
    
    @Flag(help: "Print what the service answered, as JSON.")
    var json = false
    
    // MARK: - Initializer
    // MARK: - Public
    func run() throws {
        let call = ServiceCall(to: InboxService.name)
        let payload = ["list": [String: String]()]
        
        if json {
            FileHandle.standardOutput.write(try call(payload))
        } else {
            print(LedgerReport(try call(payload, as: Ledger.self)).text)
        }
    }
    
    // MARK: - Private
}
