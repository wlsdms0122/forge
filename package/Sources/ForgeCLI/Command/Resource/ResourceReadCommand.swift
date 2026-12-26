//
//  ResourceReadCommand.swift
//  ForgeCLI
//
//  Created by JSilver on 8/9/26.
//

import ArgumentParser
import Foundation
import Forge

struct ResourceReadCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "read",
        abstract: "Read a single resource file."
    )
    
    @OptionGroup var global: GlobalOptions
    
    @Argument(help: "Path relative to the working directory.")
    var path: String
    
    @Option(help: "The most bytes to print, in whole characters. Standard error says where the file holds more.")
    var maxBytes: Int?
    
    @Flag(help: "Emit JSON (path/body/size/truncated). Default prints body only.")
    var json: Bool = false
    
    // MARK: - Initializer
    // MARK: - Public
    func run() throws {
        let client = Client(global, context: "resource read")
        
        var params: [String: JSONValue] = ["path": .string(path)]
        
        if let maxBytes { params["maximum_bytes"] = .int(maxBytes) }
        
        let result = client.call("resource.read", params)
        
        if json {
            result.printJSON()
            
            return
        }
        
        print(result["body"]?.stringValue ?? "")
        
        if result["truncated"]?.boolValue == true {
            FileHandle.standardError.write(
                line: "forge: \(path) holds \(result["size"]?.intValue ?? 0) bytes, and only its beginning is"
                    + " written; --max-bytes sets how much"
            )
        }
    }
    
    // MARK: - Private
}
