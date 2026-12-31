//
//  ConfigTable.swift
//  Forge
//
//  Created by JSilver on 11/1/26.
//

import Foundation
import TOMLKit

/// One table of a file of settings as the loader reads it. A value is read as the
/// type its key takes, and a key the loader does not read is refused, so no
/// value written in the file is dropped without a word.
struct ConfigTable {
    // MARK: - Property
    let keys: [String]
    
    private let table: TOMLTable
    private let name: String?
    /// What a refusal calls the file.
    private let file: String
    
    // MARK: - Initializer
    init(_ table: TOMLTable, name: String? = nil, file: String = "config") {
        self.table = table
        self.name = name
        self.file = file
        self.keys = table.keys.sorted()
    }
    
    // MARK: - Public
    /// Whether a text is a name as an instance and the tables are named.
    static func isName(_ text: String) -> Bool {
        text.wholeMatch(of: /[A-Za-z0-9._-]+/) != nil && text != "." && text != ".."
    }
    
    /// What a path written in a file of settings names, a relative one under
    /// the folder of the file.
    static func url(_ path: String, under folder: URL) -> URL {
        let expanded = (path as NSString).expandingTildeInPath
        
        if expanded.hasPrefix("/") { return URL(fileURLWithPath: expanded) }
        
        return URL(fileURLWithPath: expanded, relativeTo: folder).standardizedFileURL
    }
    
    /// The error that refuses this table, which names it and its file.
    func refusal(_ reason: String) -> ConfigError {
        ConfigError("\(file) \(place): \(reason)")
    }
    
    /// The name of a table goes into a path or a variable, so it is written as
    /// the name of an instance is.
    func requireName(_ name: String) throws {
        guard Self.isName(name) else { throw refusal("a name is letters, digits, '.', '_' and '-'") }
    }
    
    func admit(_ known: [String]) throws {
        let unknown = keys.filter { key in !known.contains(key) }
        
        guard unknown.isEmpty else {
            let noun = unknown.count == 1 ? "key" : "keys"
            
            throw refusal(
                "unknown \(noun) \(unknown.map { key in "'\(key)'" }.joined(separator: ", "))"
                    + "; known keys: \(known.sorted().joined(separator: ", "))"
            )
        }
    }
    
    func string(_ key: String) throws -> String? {
        try value(key, as: .string) { value in value.string }
    }
    
    func path(_ key: String) throws -> String? {
        guard let path = try string(key) else { return nil }

        guard !path.isEmpty else { throw refusal("'\(key)' is an empty path") }

        return path
    }

    func int(_ key: String) throws -> Int? {
        try value(key, as: .int) { value in value.int }
    }
    
    func positiveInt(_ key: String) throws -> Int? {
        guard let number = try int(key) else { return nil }
        
        guard number > 0 else {
            throw refusal("'\(key)' must be a positive integer, given \(number)")
        }
        
        return number
    }
    
    func bool(_ key: String) throws -> Bool? {
        try value(key, as: .bool) { value in value.bool }
    }
    
    func strings(_ key: String) throws -> [String]? {
        guard let array = try value(key, as: .array, { value in value.array }) else { return nil }
        
        let strings = array.compactMap { element in element.string }
        
        guard strings.count == array.count else {
            throw refusal("'\(key)' must be an array of strings")
        }
        
        return strings
    }
    
    func table(_ key: String) throws -> ConfigTable? {
        try value(key, as: .table) { value in value.table }.map { table in
            ConfigTable(table, name: name.map { name in "\(name).\(key)" } ?? key, file: file)
        }
    }
    
    /// A table as the JSON it says, a time as its text.
    func object(_ key: String) throws -> [String: JSONValue]? {
        guard let table = try value(key, as: .table, { value in value.table }) else { return nil }
        
        let text = table.convert(to: .json, options: [.allowUnicodeStrings, .quoteDateAndTimes, .quoteInfinitesAndNaNs])
        
        guard let object = try? JSONDecoder().decode([String: JSONValue].self, from: Data(text.utf8)) else {
            throw refusal("'\(key)' does not read as an object")
        }
        
        return object
    }
    
    /// Each entry of a table of named tables, as `[service.<name>]` is.
    func tables() throws -> [(name: String, table: ConfigTable)] {
        try keys.compactMap { key in try table(key).map { table in (key, table) } }
    }
    
    // MARK: - Private
    private var place: String {
        name.map { name in "[\(name)]" } ?? "top level"
    }
    
    private func value<Value>(
        _ key: String,
        as type: TOMLType,
        _ read: (any TOMLValueConvertible) -> Value?
    ) throws -> Value? {
        guard let value = table[key] else { return nil }
        
        guard value.type == type, let read = read(value) else {
            throw refusal("'\(key)' must be \(type), given \(value.type)")
        }
        
        return read
    }
}
