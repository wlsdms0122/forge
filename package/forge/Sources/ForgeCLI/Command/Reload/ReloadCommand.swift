//
//  ReloadCommand.swift
//  ForgeCLI
//
//  Created by JSilver on 12/25/26.
//

import ArgumentParser
import Forge
import Foundation

struct ReloadCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "reload",
        abstract: "Re-read config.toml and put in force what a running daemon can take.",
        discussion: """
            APPLIED    [provider.*], [permission.*], [pool], [service.*], and of
                       [session] default_model, context_limit, cold_compact_floor
                       and compaction_prompt. An invoke that has opened its session
                       keeps what it opened with. A raised step cap starts the
                       steps that wait, and a lowered one stops none. A service
                       the file no longer declares is stopped, one it adds is
                       started where auto_spawn is on, and a changed one takes
                       its settings as it next starts. The schedules the file
                       writes, and the files of those that were made.
            RESTART    [directory], [log], [interceptors] and [session]
                       retention_days are read as the daemon starts: those the
                       file has changed are named as waiting.

            A file `serve` would refuse is refused, and everything stays as it
            was. The daemon's environment is the one it was started with.
            """
    )
    
    @OptionGroup var global: GlobalOptions
    
    @Flag(help: "Emit JSON.")
    var json: Bool = false
    
    // MARK: - Initializer
    // MARK: - Public
    func run() throws {
        let client = Client(global, context: "reload")
        let result = client.call("daemon.reload")
        
        if json {
            result.printJSON()
            
            return
        }
        
        print(Self.text(of: result))
    }
    
    static func text(of result: JSONValue) -> String {
        func strings(_ value: JSONValue?) -> [String] { value?.arrayValue?.compactMap(\.stringValue) ?? [] }
        
        let skipped = (result["skipped"]?.arrayValue ?? []).map { table in
            "\(table["table"]?.stringValue ?? "?"): \(table["reason"]?.stringValue ?? "?")"
        }
        func changes(_ kind: String) -> [String] {
            ["added", "removed", "changed"].compactMap { change in
                let names = strings(result[kind]?[change])
                
                return names.isEmpty ? nil : "\(change): \(names.joined(separator: ", "))"
            }
        }
        let sections = [
            ("applied", strings(result["applied"])),
            ("waiting for a restart", strings(result["restart"])),
            ("skipped", skipped),
            ("services", changes("services")),
            ("schedules", changes("schedules"))
        ]
        let lines = sections.flatMap { title, items in
            items.isEmpty ? [] : ["\(title):"] + items.map { item in "  \(item)" }
        }
        
        return lines.isEmpty ? "nothing changed" : lines.joined(separator: "\n")
    }
    
    // MARK: - Private
}
