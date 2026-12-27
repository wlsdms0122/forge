//
//  WithdrawCommand.swift
//  InboxCLI
//
//  Created by JSilver on 12/27/26.
//

import ArgumentParser
import ForgeService
import Inbox

struct WithdrawCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "withdraw",
        abstract: "Close a question that was left and needs no answer any more."
    )
    
    @Argument(help: "The question's id, as `forge-inbox list` shows it.")
    var id: String
    
    // MARK: - Initializer
    // MARK: - Public
    func run() throws {
        _ = try ServiceCall(to: InboxService.name)(["withdraw": WithdrawRequest(id: id)])
    }
    
    // MARK: - Private
}
