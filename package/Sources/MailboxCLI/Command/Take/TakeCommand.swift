//
//  TakeCommand.swift
//  MailboxCLI
//
//  Created by JSilver on 12/26/26.
//

import ArgumentParser
import ForgeService
import Foundation

struct TakeCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "take",
        abstract: "Take the letters that wait under a name, and show them.",
        discussion: """
            Whoever else reads under the name does not get them any more. `forge-mailbox
            list` shows what waits without taking it.
            """
    )
    
    @Argument(help: "The name the letters are for.")
    var name: String
    
    @Flag(help: "Print what the service answered, as JSON.")
    var json = false
    
    // MARK: - Initializer
    // MARK: - Public
    func run() throws {
        let call = ServiceCall(to: MailboxService.name)
        let payload = ["take": TakeRequest(name: name)]
        
        if json {
            FileHandle.standardOutput.write(try call(payload))
        } else {
            print(MailboxReport().text(of: try call(payload, as: TakeResult.self)))
        }
    }
    
    // MARK: - Private
}
