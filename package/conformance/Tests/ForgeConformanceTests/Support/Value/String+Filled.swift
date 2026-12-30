//
//  String+Filled.swift
//  ForgeConformanceTests
//
//  Created by JSilver on 12/27/26.
//

extension String {
    /// The text with each `<name>` of `kept` replaced by the value's text.
    func filled(with kept: [String: Value]) -> String {
        kept.reduce(self) { text, entry in
            let (name, value) = entry
            
            guard text.contains("<\(name)>") else { return text }
            
            if case let .text(held) = value { return text.replacing("<\(name)>", with: held) }
            
            return text.replacing("<\(name)>", with: value.json)
        }
    }
}
