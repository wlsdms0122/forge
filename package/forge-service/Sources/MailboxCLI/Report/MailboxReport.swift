//
//  MailboxReport.swift
//  MailboxCLI
//
//  Created by JSilver on 12/26/26.
//

import Foundation
import Mailbox
import TerminalText

/// Letters for a person at a terminal. What waits comes last, next to the prompt.
struct MailboxReport {
    // MARK: - Property
    private let timeZone: TimeZone
    
    // MARK: - Initializer
    init(timeZone: TimeZone = .current) {
        self.timeZone = timeZone
    }
    
    // MARK: - Public
    func text(of result: ListResult) -> String {
        let waiting = result.waiting
            .sorted { $0.key < $1.key }
            .flatMap { name, letters in letters.map { letter in block(waiting: letter, for: name) } }
        
        return [
            ("delivered", result.delivered.map(line(delivered:))),
            ("waiting", waiting.isEmpty ? ["  none"] : waiting)
        ]
            .filter { _, entries in !entries.isEmpty }
            .map { title, entries in ([title] + entries).joined(separator: "\n") }
            .joined(separator: "\n\n")
    }
    
    func text(of result: TakeResult) -> String {
        guard !result.letters.isEmpty else { return "none" }
        
        let letters = result.letters.map { letter in
            let author = author(run: letter.from.run, says: letter.from.says)
            let head = "\(letter.id)  \(time(letter.sentAt))  \(author)"
            
            return ([head] + lines(of: letter.text)).joined(separator: "\n")
        }
        
        return (letters + (result.remaining > 0 ? ["\(result.remaining) more wait"] : []))
            .joined(separator: "\n")
    }
    
    // MARK: - Private
    private func line(delivered entry: DeliveredLetter) -> String {
        let head = "\(head(of: entry.letter, for: entry.to))  taken \(time(entry.takenAt))"
        let body = lines(of: entry.letter.text)
        
        guard let first = body.first else { return head }
        
        return "\(head)\n\(first)" + (body.count > 1 ? " (and \(body.count - 1) more)" : "")
    }
    
    private func block(waiting letter: Letter, for name: String) -> String {
        ([head(of: letter, for: name)] + lines(of: letter.text)).joined(separator: "\n")
    }
    
    private func head(of letter: Letter, for name: String) -> String {
        let author = author(run: letter.from.caller.run, says: letter.from.says)
        
        return "  \(letter.id)  \(time(letter.sentAt))  \(author) to \(TerminalText(name))"
    }
    
    /// The run is known for certain, and the name in quotes is what it says.
    private func author(run: String?, says: String?) -> String {
        let run = run.map { run in "run \(TerminalText(run))" } ?? "no run"
        
        guard let says else { return run }
        
        return "\(run) \"\(TerminalText(says))\""
    }
    
    private func lines(of text: String) -> [String] {
        text
            .split(whereSeparator: \.isNewline)
            .map { line in "      | \(TerminalText(String(line)))" }
    }
    
    private func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "MM-dd HH:mm"
        
        return formatter.string(from: date)
    }
}
