//
//  LedgerReport.swift
//  InboxCLI
//
//  Created by JSilver on 12/25/26.
//

import Foundation
import Inbox
import TerminalText

/// A ledger for a person at a terminal. What waits for them comes last, next
/// to the prompt.
struct LedgerReport {
    // MARK: - Property
    private let ledger: Ledger
    private let timeZone: TimeZone
    
    var text: String {
        [
            ("remembered", ledger.remembered.map(line(remembered:))),
            ("closed", ledger.closed.map(line(closed:))),
            ("answered, not taken yet", ledger.answered.map(line(answered:))),
            ("open", ledger.open.isEmpty ? ["  none"] : ledger.open.map(block(open:)))
        ]
            .filter { _, entries in !entries.isEmpty }
            .map { title, entries in ([title] + entries).joined(separator: "\n") }
            .joined(separator: "\n\n")
    }
    
    // MARK: - Initializer
    init(_ ledger: Ledger, timeZone: TimeZone = .current) {
        self.ledger = ledger
        self.timeZone = timeZone
    }
    
    // MARK: - Public
    // MARK: - Private
    private func line(remembered entry: RememberedAnswer) -> String {
        "  \(visible(entry.group))  \(visible(entry.subject))  \(summary(entry.answer))"
    }
    
    private func line(answered entry: AnsweredQuestion) -> String {
        let end = summary(entry.answer, remembered: entry.remembered)
        
        return line(entry.question, at: entry.answeredAt, end: "\(end)  group \(visible(entry.question.group ?? ""))")
    }
    
    private func line(closed entry: ClosedQuestion) -> String {
        let end =
            switch entry.outcome {
            case let .answered(answer, _, remembered):
                summary(answer, remembered: remembered)
            
            case .unanswered:
                "unanswered"
            }
        
        return line(entry.question, at: entry.closedAt, end: end)
    }
    
    private func line(_ question: Question, at date: Date, end: String) -> String {
        let head = "  \(question.id)  \(time(date))  \(visible(question.title))  \(end)"
        let body = lines(of: question)
        
        guard let first = body.first else { return head }
        
        return "\(head)\n\(first)" + (body.count > 1 ? " (and \(body.count - 1) more)" : "")
    }
    
    private func block(open question: Question) -> String {
        var lines = ["  \(question.id)  \(time(question.askedAt))  \(visible(question.title))"]
        
        lines += self.lines(of: question)
        lines += question.choices.map { choice in "      \(visible(choice.id)): \(visible(choice.title))" }
        
        if let group = question.group { lines.append("      group \(visible(group))") }
        if !question.from.runID.isEmpty {
            lines.append("      \(question.isLeft ? "left by" : "from") run \(visible(question.from.runID))")
        }
        
        return lines.joined(separator: "\n")
    }
    
    /// The body, a line each.
    private func lines(of question: Question) -> [String] {
        (question.body ?? "")
            .split(whereSeparator: \.isNewline)
            .map { line in "      | \(visible(String(line)))" }
    }
    
    private func summary(_ answer: Answer, remembered: Bool) -> String {
        summary(answer) + (remembered ? " (remembered)" : "")
    }
    
    private func summary(_ answer: Answer) -> String {
        [answer.choice, answer.text.map { text in "\"\(text)\"" }]
            .compactMap { part in part.map(visible) }
            .joined(separator: " ")
    }
    
    private func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "MM-dd HH:mm"
        
        return formatter.string(from: date)
    }
    
    private func visible(_ text: String) -> String {
        TerminalText(text).description
    }
}
