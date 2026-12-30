//
//  ListCommand.swift
//  MailboxCLI
//
//  Created by JSilver on 12/26/26.
//

import ArgumentParser
import ForgeService
import Foundation

struct ListCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "list",
        abstract: "Show the letters lately delivered and those that wait. Takes none."
    )
    
    @Flag(help: "Print what the service answered, as JSON.")
    var json = false
    
    // MARK: - Initializer
    // MARK: - Public
    func run() throws {
        let call = ServiceCall(to: MailboxService.name)
        let payload = ["list": [String: String]()]
        
        if json {
            FileHandle.standardOutput.write(try call(payload))
        } else {
            print(MailboxReport().text(of: try call(payload, as: ListResult.self)))
        }
    }
    
    // MARK: - Private
}
