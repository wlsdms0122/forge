//
//  TerminalText.swift
//  TerminalText
//
//  Created by JSilver on 12/26/26.
//

/// A text a program wrote, as a person at a terminal is shown it. Written as it
/// is, it could move the cursor or turn the text around, and so show another
/// text than it holds: a character that does so is shown as its number.
public struct TerminalText: CustomStringConvertible {
    // MARK: - Property
    public let description: String
    
    // MARK: - Initializer
    public init(_ text: String) {
        self.description = text.unicodeScalars
            .map { scalar in
                let isControl = scalar.properties.generalCategory == .control && scalar != "\t"
                
                return isControl || scalar.properties.isBidiControl
                    ? "\\u{\(String(scalar.value, radix: 16))}"
                    : String(scalar)
            }
            .joined()
    }
    
    // MARK: - Public
    // MARK: - Private
}
