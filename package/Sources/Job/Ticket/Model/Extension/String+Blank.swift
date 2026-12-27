//
//  String+Blank.swift
//  Job
//
//  Created by JSilver on 12/28/26.
//

extension String {
    var isBlank: Bool { allSatisfy(\.isWhitespace) }
}
