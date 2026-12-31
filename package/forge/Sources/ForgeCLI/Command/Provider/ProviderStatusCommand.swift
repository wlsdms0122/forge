//
//  ProviderStatusCommand.swift
//  ForgeCLI
//
//  Created by JSilver on 12/31/26.
//

import ArgumentParser
import Forge
import Foundation

struct ProviderStatusCommand: ParsableCommand {
    private struct Row {
        let left: String
        let note: String?
    }
    
    // MARK: - Property
    private static let minimumNoteColumn = 36
    private static let sectionWidth = 7
    
    static let configuration = CommandConfiguration(
        commandName: "status",
        abstract: "Show installation, login, and quota status of configured providers.",
        discussion: """
            Prints one block per configured `[provider.<name>]`, or for the one
            provider named. Unsupported sections are omitted in plain output and
            marked `unsupported` in `--json`. Active probes are cached for 60
            seconds and timed out after 10 seconds, keeping the last known value
            beside any error.
            """
    )
    
    @OptionGroup var global: GlobalOptions
    
    @Argument(help: "Provider name. Omit to show all configured providers.")
    var name: String?
    
    @Flag(help: "Emit JSON.")
    var json: Bool = false
    
    // MARK: - Initializer
    // MARK: - Public
    func run() throws {
        let client = Client(global, context: "provider status")
        var parameters: [String: JSONValue] = [:]
        
        if let name { parameters["name"] = .string(name) }
        
        let result = client.call("provider.status", parameters)
        
        if json {
            result.printJSON()
            
            return
        }
        
        print(Self.text(of: result))
    }
    
    static func text(of result: JSONValue) -> String {
        let providers = result["providers"]?.arrayValue ?? []
        
        guard !providers.isEmpty else { return "(no providers configured)" }
        
        let blocks = providers.map(rows(of:))
        let maxLeftWithNote = blocks
            .flatMap { rows in rows }
            .compactMap { row in row.note == nil ? nil : row.left.count }
            .max() ?? 0
        let noteColumn = max(minimumNoteColumn, maxLeftWithNote + 2)
        
        return blocks
            .map { block in
                block.map { row in
                    guard let note = row.note else { return row.left }
                    
                    let gap = String(repeating: " ", count: max(2, noteColumn - row.left.count))
                    
                    return row.left + gap + note
                }
                .joined(separator: "\n")
            }
            .joined(separator: "\n\n")
    }
    
    // MARK: - Private
    private static func rows(of provider: JSONValue) -> [Row] {
        let name = provider["name"]?.stringValue ?? "?"
        let kind = provider["kind"]?.stringValue ?? "?"
        var lines: [Row] = [Row(left: "\(name)  (\(kind))", note: nil)]
        
        if let installation = provider["installation"] {
            lines += installationRows(installation)
        }
        
        if let login = provider["login"] {
            lines += loginRows(login)
        }
        
        if let quota = provider["quota"] {
            lines += quotaRows(quota)
        }
        
        for sectionName in ["installation", "login", "quota"] {
            if let code = provider[sectionName]?["error"]?["code"]?.stringValue {
                lines.append(Row(left: sectionLine("error", value: "\(sectionName) \(code)"), note: nil))
            }
        }
        
        return lines
    }
    
    private static func installationRows(_ section: JSONValue) -> [Row] {
        switch section["state"]?.stringValue {
        case "known":
            let installed = section["installed"]?.boolValue ?? false
            let text = installed ? (section["version"]?.stringValue ?? "unknown") : "missing"
            
            return [Row(left: sectionLine("version", value: text), note: nil)] + nativeRows(of: section)
        
        case "unknown":
            return [Row(left: sectionLine("version", value: "unknown"), note: nil)]
        
        default:
            return []
        }
    }
    
    private static func loginRows(_ section: JSONValue) -> [Row] {
        switch section["state"]?.stringValue {
        case "known":
            let loggedIn = (section["logged_in"]?.boolValue ?? false) ? "yes" : "no"
            let plan = section["plan"]?.stringValue
            let value = plan.map { plan in "\(loggedIn)  \(plan)" } ?? loggedIn
            let note = section["expires_at"]?.stringValue.map { expires in "expires \(expires)" }
            
            return [Row(left: sectionLine("login", value: value), note: note)] + nativeRows(of: section)
        
        case "unknown":
            return [Row(left: sectionLine("login", value: "unknown"), note: nil)]
        
        default:
            return []
        }
    }
    
    private static func quotaRows(_ section: JSONValue) -> [Row] {
        switch section["state"]?.stringValue {
        case "known":
            let observed = section["observed_at"]?.stringValue
            var lines: [Row] = [
                Row(left: "  quota", note: observed.map { at in "seen \(at)" })
            ]
            let groups = section["groups"]?.arrayValue ?? []
            let native = section["native"]?.objectValue ?? [:]
            let unnamedLabels = groups
                .filter { group in group["name"]?.stringValue?.isEmpty != false }
                .flatMap { group in group["windows"]?.arrayValue ?? [] }
                .compactMap { entry in entry["window"]?.stringValue }
                + Array(native.keys)
            let unnamedWidth = max(2, unnamedLabels.map(\.count).max() ?? 0)
            
            for group in groups {
                let groupName = group["name"]?.stringValue.flatMap { name in name.isEmpty ? nil : name }
                let windows = group["windows"]?.arrayValue ?? []
                let indent: String
                let labelWidth: Int
                
                if let groupName {
                    lines.append(Row(left: "    \(groupName)", note: nil))
                    indent = "      "
                    labelWidth = max(2, windows.compactMap { entry in entry["window"]?.stringValue?.count }.max() ?? 0)
                } else {
                    indent = "    "
                    labelWidth = unnamedWidth
                }
                
                for entry in windows {
                    let window = entry["window"]?.stringValue ?? "?"
                    let remaining = entry["remaining"]?.doubleValue
                        ?? entry["remaining"]?.intValue.map(Double.init)
                    let leftValue = remaining.map { fraction in "\(Int((fraction * 100).rounded()))%" } ?? "-"
                    let windowPadding = String(repeating: " ", count: max(0, labelWidth - window.count))
                    let valuePadding = String(repeating: " ", count: max(0, 4 - leftValue.count))
                    let left = "\(indent)\(window)\(windowPadding)  \(valuePadding)\(leftValue)"
                    
                    var notes: [String] = []
                    
                    if let resets = entry["resets_at"]?.stringValue { notes.append("resets \(resets)") }
                    if let entryObserved = entry["observed_at"]?.stringValue { notes.append("seen \(entryObserved)") }
                    
                    lines.append(Row(left: left, note: notes.isEmpty ? nil : notes.joined(separator: "  ")))
                }
            }
            
            lines += nativeRows(of: section, labelWidth: unnamedWidth)
            
            return lines
        
        case "unknown":
            return [Row(left: sectionLine("quota", value: "unknown"), note: nil)]
        
        default:
            return []
        }
    }
    
    private static func nativeRows(of section: JSONValue, labelWidth: Int? = nil) -> [Row] {
        guard let native = section["native"]?.objectValue, !native.isEmpty else { return [] }
        
        let keys = native.keys.sorted()
        let width = max(labelWidth ?? 0, keys.map(\.count).max() ?? 0)
        
        return keys.map { key in
            let padding = String(repeating: " ", count: max(0, width - key.count))
            let value = native[key]?.plainText ?? ""
            
            return Row(left: "    \(key)\(padding)  \(value)", note: nil)
        }
    }
    
    private static func sectionLine(_ label: String, value: String) -> String {
        let padding = String(repeating: " ", count: max(0, sectionWidth - label.count))
        
        return "  \(label)\(padding)  \(value)"
    }
}
