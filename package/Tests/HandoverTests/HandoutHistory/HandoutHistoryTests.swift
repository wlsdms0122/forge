//
//  HandoutHistoryTests.swift
//  HandoverTests
//
//  Created by JSilver on 12/27/26.
//

import Handover
import Testing

@Suite("HandoutHistory Tests")
struct HandoutHistoryTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("a call is given the first items that fit within 9,300 units, and one that is larger alone", arguments: [
        ([4_000, 5_300, 1], 2),
        ([4_000, 5_301], 1),
        ([9_301, 1], 1),
        ([1, 9_300], 1),
        ([], 0)
    ])
    func giveIsLimited(sizes: [Int], count: Int) {
        // Given
        var sut = HandoutHistory<Int>()
        
        // When
        let items = sut.give(sizes, under: "name", to: "call") { size in size }
        
        // Then
        #expect(items == Array(sizes.prefix(count)))
    }
    
    @Test("what a call was given is taken back once, under its name")
    func takeBackIsOnce() {
        // Given
        var sut = HandoutHistory<Int>()
        _ = sut.give([1, 2], under: "name", to: "call") { _ in 1 }
        _ = sut.give([3], under: "other", to: "another") { _ in 1 }
        
        // When
        let first = sut.takeBack(from: "call")
        let second = sut.takeBack(from: "call")
        
        // Then
        #expect(first?.name == "name")
        #expect(first?.items == [1, 2])
        #expect(second?.items == nil)
    }
    
    @Test("the latest two hundred calls that were given something are held, and no call that was given nothing")
    func handoutsAreLimited() {
        // Given
        var sut = HandoutHistory<Int>()
        
        for number in 0...200 {
            _ = sut.give([number], under: "name", to: "\(number)") { _ in 1 }
            _ = sut.give([], under: "name", to: "nothing \(number)") { _ in 1 }
        }
        
        // When
        let lost = sut.takeBack(from: "0")
        let held = sut.takeBack(from: "1")
        let nothing = sut.takeBack(from: "nothing 200")
        
        // Then
        #expect(lost?.items == nil)
        #expect(held?.items == [1])
        #expect(nothing?.items == nil)
    }
    
    // MARK: - Public
    // MARK: - Private
}
