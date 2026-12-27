//
//  JobReport.swift
//  JobCLI
//
//  Created by JSilver on 12/28/26.
//

import Foundation
import Job
import TerminalText

/// Tickets for a person at a terminal.
struct JobReport {
    // MARK: - Property
    private let timeZone: TimeZone
    
    // MARK: - Initializer
    init(timeZone: TimeZone = .current) {
        self.timeZone = timeZone
    }
    
    // MARK: - Public
    func text(of result: ChangeResult) -> String {
        "\(result.id)  \(name(of: result.status))"
    }
    
    func text(of result: ListResult) -> String {
        let rows = result.jobs.map { row in
            let head = "\(row.id)  [\(name(of: row.status))]  \(plain(row.title))"
            
            return head
                + (row.parentJob.map { parent in "  part of \(parent)" } ?? "")
                + (row.active.isEmpty ? "" : "  active: \(row.active.joined(separator: ", "))")
        }
        let unreadable = result.unreadable.map { name in "does not read: \(plain(name))" }
        
        return (rows.isEmpty ? ["none"] : rows).joined(separator: "\n")
            + unreadable.map { line in "\n" + line }.joined()
    }
    
    func text(of result: ShowResult) -> String {
        let job = result.job
        let head = [
            "\(job.id)  [\(name(of: job.status))]  \(plain(job.title))",
            job.parentJob.map { parent in "part of \(parent)" },
            "created \(time(job.createdAt)) by \(name(of: job.createdBy))",
            "updated \(time(job.updatedAt)) by \(name(of: job.updatedBy))"
        ]
        let sections: [(title: String, entries: [String])] = [
            ("brief", job.brief.isEmpty ? [] : lines(of: job.brief)),
            ("refs", job.references.map(line(reference:))),
            ("plan", job.plan.map { item in "  \(item.id). [\(name(of: item.status))] \(plain(item.description))" }),
            ("children", result.children.map { child in
                "  \(child.id)  [\(name(of: child.status))]  \(plain(child.title))"
            }),
            ("runs", job.runs.map(line(run:))),
            ("comments", job.comments.flatMap(lines(comment:)))
        ]
        let blocks = sections
            .filter { _, entries in !entries.isEmpty }
            .map { title, entries in ([title] + entries).joined(separator: "\n") }
        
        return ([head.compactMap(\.self).joined(separator: "\n")] + blocks).joined(separator: "\n\n")
    }
    
    // MARK: - Private
    private func line(reference: Reference) -> String {
        let note = reference.note.map { note in "  \(plain(note))" } ?? ""
        
        return "  \(plain(reference.address))\(note)"
    }
    
    private func lines(comment: Comment) -> [String] {
        let head = "  \(time(comment.ts))  \(name(of: comment.by))"
        
        return [head] + lines(of: comment.note).map { line in "  " + line }
    }
    
    private func line(run: RunRecord) -> String {
        let head = "  \(run.run)  \(run.result?.rawValue ?? "active")  took it up \(time(run.attachedAt))"
        
        return head
            + (run.endedAt.map { date in ", ended \(time(date))" } ?? "")
            + (run.error.map { error in "\n    \(plain(error.type)): \(plain(error.message))" } ?? "")
    }
    
    private func name(of status: Status?) -> String {
        status?.rawValue ?? "-"
    }
    
    private func name(of author: Author) -> String {
        [author.principal ?? "unknown", author.run.map { run in "run \(run)" }]
            .compactMap(\.self)
            .joined(separator: ", ")
    }
    
    private func lines(of text: String) -> [String] {
        text.split(separator: "\n", omittingEmptySubsequences: false).map { line in "  " + plain(String(line)) }
    }
    
    private func plain(_ text: String) -> String {
        TerminalText(text).description
    }
    
    private func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        
        return formatter.string(from: date)
    }
}
