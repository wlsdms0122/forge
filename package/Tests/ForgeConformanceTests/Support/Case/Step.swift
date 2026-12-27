//
//  Step.swift
//  ForgeConformanceTests
//
//  Created by JSilver on 12/27/26.
//

import Yams

/// One thing done to an instance, and what has to come of it.
struct Step: Sendable {
    enum Speaker: Sendable {
        case admin
        case nobody
        case token(String)
    }
    
    enum Action: Sendable {
        /// A request under a method, over the socket.
        case call(method: String, parameters: Value)
        /// A line as it is, over the socket.
        case send(String)
        /// The command line, with what it reads on its standard input.
        case run([String], input: String)
        /// The next line of what was opened, or the next that is as expected.
        case from(String, seeking: Bool)
        /// A line to the standard input of a command that was opened.
        case tell(String, String)
        case close(String)
        /// The text of a file under the home of the instance.
        case read(String)
        case write([String: String])
        case restart(killed: Bool)
    }
    
    // MARK: - Property
    private static let names = [
        "call", "params", "send", "run", "input", "from", "seek", "tell", "text", "close", "read", "write", "restart",
        "as", "open", "expect", "within", "keep"
    ]
    
    let action: Action
    let speaker: Speaker
    /// The name under which what the action opened stays open.
    let opened: String?
    let expectation: Expectation?
    /// For how many seconds the action is done again until it comes to what is
    /// expected.
    let patience: Double?
    /// Names for parts of what came back, each at a path.
    let kept: [String: String]
    
    // MARK: - Initializer
    init(_ node: Node) throws {
        let entries = try node.entries(of: Self.names)
        
        self.action = try Self.action(entries)
        self.speaker = try entries["as"].map { node in node.null == nil ? .token(try node.text()) : .nobody } ?? .admin
        self.opened = try entries["open"]?.text()
        self.expectation = try entries["expect"].map(Expectation.init)
        self.patience = entries["within"]?.float
        self.kept = try entries["keep"]?.textEntries() ?? [:]
    }
    
    // MARK: - Public
    // MARK: - Private
    private static func action(_ entries: [String: Node]) throws -> Action {
        if let method = entries["call"] {
            return .call(method: try method.text(), parameters: try entries["params"].map(Value.init) ?? .fields([:]))
        }
        
        if let line = entries["send"] { return .send(try line.text()) }
        
        if let arguments = entries["run"] {
            return .run(try arguments.texts(), input: try entries["input"]?.text() ?? "")
        }
        
        if let name = entries["from"] { return .from(try name.text(), seeking: false) }
        
        if let name = entries["seek"] { return .from(try name.text(), seeking: true) }
        
        if let name = entries["tell"] { return .tell(try name.text(), try entries["text"]?.text() ?? "") }
        
        if let name = entries["close"] { return .close(try name.text()) }
        
        if let path = entries["read"] { return .read(try path.text()) }
        
        if let files = entries["write"] { return .write(try files.textEntries()) }
        
        if let how = entries["restart"] { return .restart(killed: try how.text() == "killed") }
        
        throw ConformanceError("a step does nothing: \(entries.keys.sorted())")
    }
}
