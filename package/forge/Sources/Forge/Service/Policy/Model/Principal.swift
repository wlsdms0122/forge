//
//  Principal.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

enum Principal {
    /// Whoever runs the instance.
    static let administrator = "system:admin"
    
    private static let runClass = "cli:"
    private static let administratorClass = "admin:"
    
    /// Who a run of the workflow at `path` acts as, whoever started it.
    static func run(of path: String) -> String { "\(runClass)\(path)" }
    
    /// Who a schedule starts its workflow as.
    static func schedule(_ id: String) -> String { "system:schedule:\(id)" }
    
    /// The path of the workflow this principal is a run of, or nil for any other.
    static func workflow(of principal: String) -> String? {
        principal.hasPrefix(runClass) ? String(principal.dropFirst(runClass.count)) : nil
    }
    
    /// Whether this is one who runs the instance, the unnamed one or a named one.
    static func isAdministrator(_ principal: String) -> Bool {
        if principal == administrator { return true }
        
        guard principal.hasPrefix(administratorClass) else { return false }
        
        let user = principal.dropFirst(administratorClass.count)
        
        return !user.isEmpty && user.allSatisfy { character in
            character.isASCII
                && (character.isLetter
                    || character.isNumber
                    || character == "_"
                    || character == "."
                    || character == "-")
        }
    }
    
    static func matches(pattern: String, principal: String) -> Bool {
        if pattern == "*" { return true }
        if pattern == principal { return true }
        
        if pattern.hasSuffix(":*") {
            let prefix = String(pattern.dropLast(1))
            
            return principal.hasPrefix(prefix)
        }
        
        return false
    }
    
    static func isValidPattern(_ pattern: String) -> Bool {
        guard pattern.contains("*") else { return true }
        
        return pattern == "*"
            || (pattern.hasSuffix(":*") && !pattern.dropLast(2).contains("*"))
    }
}
