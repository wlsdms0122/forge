//
//  Request.swift
//  Inbox
//
//  Created by JSilver on 12/25/26.
//

/// What is asked of the inbox.
public enum Request: Equatable, Sendable {
    case ask(AskRequest)
    case leave(LeaveRequest)
    case take(TakeRequest)
    case withdraw(WithdrawRequest)
    case list
    case wait(WaitRequest)
    case answer(AnswerRequest)
    case forget(ForgetRequest)
}
