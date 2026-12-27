//
//  Channel.swift
//  ForgeConformanceTests
//
//  Created by JSilver on 12/27/26.
//

/// Something that stays open and says lines.
protocol Channel {
    var lines: LineReader { get }
    
    func tell(_ line: String) throws
    func close()
}
