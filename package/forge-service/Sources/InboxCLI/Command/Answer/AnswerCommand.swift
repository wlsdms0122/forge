//
//  AnswerCommand.swift
//  InboxCLI
//
//  Created by JSilver on 12/25/26.
//

import ArgumentParser
import ForgeService
import Foundation
import Inbox

struct AnswerCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "answer",
        abstract: "Answer an open question.",
        discussion: """
            Whoever left the question is woken to read the answer, by the workflow
            `inbox:wake.yaml`. Where that does not come about, the answer is kept
            all the same: the command says why, and exits 0.
            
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
    
    @Flag(help: "Print whom the answer woke and whom it did not, as JSON.")
    var json = false
    
    // MARK: - Initializer
    // MARK: - Public
    func run() throws {
        let inbox = ServiceCall(to: InboxService.name)
        let request = AnswerRequest(id: id, answer: Answer(choice: choice, text: text), remember: remember)
        // Looked up before the answer is given: nothing that fails after that
        // may read as if it was not.
        let question = try inbox(["list": [String: String]()], as: Ledger.self).open.first { open in open.id == id }
        
        _ = try inbox(["answer": request])
        
        // One that was asked has its asker waiting for the answer.
        let group = question.flatMap { question in question.isLeft ? question.group : nil }
        let result = group.map(wake) ?? WakeResult(woken: [], left: [])
        
        if json {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            
            print(String(decoding: try encoder.encode(result), as: UTF8.self))
        } else if let group, let text = WakeReport(result, group: group).text {
            FileHandle.standardError.write(Data("\(text)\n".utf8))
        }
    }
    
    // MARK: - Private
    private func wake(_ group: String) -> WakeResult {
        do {
            return try WorkflowCall(of: WakeResult.workflow, patience: 10)(as: WakeResult.self)
        } catch {
            return WakeResult(woken: [], left: [UnwokenGroup(group: group, reason: error.reason)])
        }
    }
}
