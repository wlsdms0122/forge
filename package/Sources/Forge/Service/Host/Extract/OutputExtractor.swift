//
//  OutputExtractor.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

enum OutputExtractor {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Public
    // The values the declarations name, read out of the text. A text that
    // does not hold what they ask fails with `OutputResolutionError`.
    static func extract(
        stdout: String,
        declarations: [String: OutputSpec]
    ) throws -> JSONValue {
        if declarations["_raw"] != nil {
            throw OutputDeclarationError(
                "outputs key `_raw` is reserved (auto-injected with raw stdout)"
            )
        }
        
        let needsJSON = declarations.values.contains { spec in
            if case .path = spec.extractor { return true } else { return false }
        }
        
        let parsedJSON = needsJSON
            ? try? JSONDecoder().decode(JSONValue.self, from: Data(stdout.utf8))
            : nil
        
        var result: [String: JSONValue] = ["_raw": .string(stdout)]
        
        for (key, spec) in declarations.sorted(by: { left, right in left.key < right.key }) {
            result[key] = try evaluate(
                spec: spec,
                key: key,
                stdout: stdout,
                parsedJSON: parsedJSON
            )
        }
        
        return .object(result)
    }
    
    // MARK: - Private
    private static func evaluate(
        spec: OutputSpec,
        key: String,
        stdout: String,
        parsedJSON: JSONValue?
    ) throws -> JSONValue {
        let found: JSONValue?
        
        switch spec.extractor {
        case let .path(path):
            guard let parsed = parsedJSON else {
                throw OutputResolutionError(
                    "outputs.\(key): path `\(path.expression)` reads JSON, and stdout is not"
                        + " JSON. first 200 chars: \(stdout.prefix(200))"
                )
            }
            
            do {
                found = try path.evaluate(on: parsed)
            } catch JSONPath.EvalError.notFound(let message) {
                guard spec.canOmit else { throw OutputResolutionError("outputs.\(key): \(message)") }
                
                found = nil
            }
        
        case let .regex(regex):
            found = try matchRegex(regex, in: stdout, key: key, canOmit: spec.canOmit)
                .map { text in try value(of: text, as: spec.type, key: key) }
        
        case let .line(line):
            found = try matchLine(line, in: stdout)
                .map { text in try value(of: text, as: spec.type, key: key) }
        }
        
        guard let found, found != .null else {
            guard let fallback = spec.default else {
                throw OutputResolutionError(
                    "outputs.\(key): no value (declare a `default` — e.g. `null` — to allow)"
                )
            }
            
            return fallback
        }
        
        guard let read = spec.type.read(found) else {
            throw OutputResolutionError("outputs.\(key): \(Self.shown(found)) is no \(spec.type.rawValue)")
        }
        
        return read
    }
    
    /// What a text found outside of JSON is a value of: the JSON it writes
    /// where that is asked for, and itself otherwise.
    private static func value(
        of text: String,
        as type: OutputSpec.CoerceType,
        key: String
    ) throws -> JSONValue {
        guard type == .json else { return .string(text) }
        
        do {
            return try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
        } catch {
            throw OutputResolutionError("outputs.\(key): \(shown(.string(text))) is no json")
        }
    }
    
    private static func matchRegex(
        _ regex: NSRegularExpression,
        in stdout: String,
        key: String,
        canOmit: Bool
    ) throws -> String? {
        let range = NSRange(stdout.startIndex..<stdout.endIndex, in: stdout)
        
        guard let match = regex.firstMatch(in: stdout, options: [], range: range) else {
            if canOmit { return nil }
            
            throw OutputResolutionError("outputs.\(key): regex `\(regex.pattern)` did not match")
        }
        
        let captureIndex = match.numberOfRanges > 1 ? 1 : 0
        let matchedRange = match.range(at: captureIndex)
        
        guard
            matchedRange.location != NSNotFound,
            let swiftRange = Range(matchedRange, in: stdout)
        else {
            if canOmit { return nil }
            
            throw OutputResolutionError(
                "outputs.\(key): regex `\(regex.pattern)` matched but capture group missing"
            )
        }
        
        return String(stdout[swiftRange])
    }
    
    private static func matchLine(_ line: Int, in stdout: String) -> String? {
        var body = stdout
        
        if body.last?.isNewline == true { body.removeLast() }
        
        let lines = Lines.split(body).map(String.init)
        let actual = line < 0 ? lines.count + line : line
        
        guard actual >= 0, actual < lines.count else { return nil }
        
        return lines[actual]
    }
    
    /// A value as a message shows it: its JSON, cut to its first 200 characters.
    private static func shown(_ value: JSONValue) -> String {
        String(((try? value.text()) ?? "").prefix(200))
    }
}
