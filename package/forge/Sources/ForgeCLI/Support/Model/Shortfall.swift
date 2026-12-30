//
//  Shortfall.swift
//  ForgeCLI
//
//  Created by JSilver on 12/30/26.
//

import Forge
import Foundation

/// Why something the configuration names is not there, as a daemon tells it.
struct Shortfall {
    // MARK: - Property
    private let reason: String
    private let logFile: String?
    
    /// The reason, and below it the last lines of the log it names, where this
    /// user may read that.
    var lines: [String] {
        guard let logFile else { return [reason] }
        
        return [reason, "log: \(logFile)"] + lastLines(of: logFile).map { line in "  | \(line)" }
    }
    
    // MARK: - Initializer
    init?(_ row: JSONValue) {
        guard let reason = row["reason"]?.stringValue else { return nil }
        
        self.reason = reason
        self.logFile = row["log_file"]?.stringValue
    }
    
    // MARK: - Public
    // MARK: - Private
    private func lastLines(of path: String) -> [String] {
        guard
            let handle = FileHandle(forReadingAtPath: path),
            let end = try? handle.seekToEnd()
        else {
            return []
        }
        
        defer { try? handle.close() }
        
        guard
            (try? handle.seek(toOffset: end - min(end, 4_096))) != nil,
            let data = try? handle.readToEnd()
        else {
            return []
        }
        
        return String(decoding: data, as: UTF8.self)
            .split(whereSeparator: \.isNewline)
            .filter { line in !line.allSatisfy(\.isWhitespace) }
            .suffix(5)
            .map { line in printable(line.prefix(200)) + (line.count > 200 ? "…" : "") }
    }
    
    /// A terminal obeys a control character it is given.
    private func printable(_ line: Substring) -> String {
        let scalars = line.unicodeScalars.filter { scalar in !CharacterSet.controlCharacters.contains(scalar) }
        
        return String(String.UnicodeScalarView(scalars))
    }
}
