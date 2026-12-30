//
//  Reply+Inbox.swift
//  InboxCLI
//
//  Created by JSilver on 12/26/26.
//

import ForgeService
import Inbox

extension ForgeService.Reply {
    init(_ reply: Inbox.Reply) {
        switch reply.content {
        case let .answer(answer, remembered):
            self.init(
                to: reply.calls,
                result: AnswerResult(choice: answer.choice, text: answer.text, remembered: remembered)
            )
        
        case let .left(id):
            self.init(to: reply.calls, result: ["id": id])
        
        case let .answers(answers, remaining):
            self.init(
                to: reply.calls,
                result: TakeResult(answers: answers.map(TakenAnswer.init), remaining: remaining)
            )
        
        case let .ledger(ledger):
            self.init(to: reply.calls, result: ledger)
        
        case .done:
            self.init(to: reply.calls, result: [String: String]())
        
        case let .refusal(refusal):
            self.init(to: reply.calls, error: refusal.description)
        }
    }
}
