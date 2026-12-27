//
//  StringProtocol+Blank.swift
//  Forge
//
//  Created by JSilver on 12/27/26.
//

extension StringProtocol {
    /// The text without the blanks at its ends, the characters of Unicode's `White_Space`.
    func trimmingBlanks() -> String {
        let isBlank = { (scalar: Unicode.Scalar) in scalar.properties.isWhitespace }
        let begun = unicodeScalars.drop(while: isBlank)
        
        guard let last = begun.lastIndex(where: { scalar in !isBlank(scalar) }) else { return "" }
        
        return String(String.UnicodeScalarView(begun[...last]))
    }
}
