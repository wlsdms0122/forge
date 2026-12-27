//
//  AnswerCommand.swift
//  InboxCLI
//
//  Created by JSilver on 12/25/26.
//

import ArgumentParser
import ForgeService
import Inbox

struct AnswerCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "answer",
        abstract: "Answer an open question.",
        discussion: """
            forge-inbox answer 3f9a12bc allow
            forge-inbox answer 3f9a12bc deny --text "not on a Friday"
            forge-inbox answer 77e0c1d4 --text "call it atlas"
            """
    )
    
    @Argument(help: "The question's id, as `forge-inbox list` shows it.")
    var id: String
    
    @Argument(help: "The id of one of its choices.")
    var choice: String?
    
    @Option(help: "What to say. A question without choices takes this alone.")
    var text: String?
    
    @Flag(help: "Give the same answer to the same subject of its group from now on.")
    var remember = false
    
    // MARK: - Initializer
    // MARK: - Public
    func run() throws {
        let answer = Answer(choice: choice, text: text)
        
        let request = AnswerRequest(id: id, answer: answer, remember: remember)
        
        _ = try ServiceCall(to: InboxService.name)(["answer": request])
    }
    
    // MARK: - Private
}
