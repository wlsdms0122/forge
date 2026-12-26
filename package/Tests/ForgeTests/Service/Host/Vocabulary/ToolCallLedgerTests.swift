//
//  ToolCallLedgerTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/26/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("ToolCallLedger Tests")
struct ToolCallLedgerTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("once the process is over no text is handed over, and what waited is unread", arguments: [true, false])
    func textIsHandedToNoProcessThatIsOver(isToldByBackend: Bool) async throws {
        // Given
        let events = OrderedCollector<AgentTurnEvent>()
        let sut = ToolCallLedger(slots: FreeStepSlot(), telling: { event in events.append(event) })
        await Self.add([("a", "in time"), ("b", "late")], to: sut, handing: "a")
        
        // When
        if isToldByBackend {
            await sut.processDidEnd()
        } else {
            await sut.finish()
        }
        
        let answer = await sut.takeContext(endedBy: Self.use("b"), limit: 10_000)
        
        // Then
        #expect(answer == nil)
        #expect(await sut.unread(isFailed: false).map(\.context.text) == ["late"])
        #expect(await sut.handedOver == ["a": "in time"])
        #expect(events.elements == [.contextAdded(Self.use("a"), "in time")])
    }
    
    @Test("a text that fits does not go before an earlier one that waits for room")
    func textsGoInTheOrderReturned() async throws {
        // Given
        let (first, second) = (String(repeating: "a", count: 6000), String(repeating: "b", count: 6000))
        let sut = ToolCallLedger(slots: FreeStepSlot(), telling: { _ in })
        await Self.add([("a", first), ("b", second), ("c", "short")], to: sut)
        
        // When
        let answers = [
            await sut.takeContext(endedBy: Self.use("d"), limit: 10_000),
            await sut.takeContext(endedBy: Self.use("e"), limit: 10_000)
        ]
        
        // Then
        #expect(answers == [first, "\(second)\n\nshort"])
    }
    
    @Test("the blank line between two texts counts against the limit of an answer", arguments: [
        (4998, true), (4999, false), (5000, false)
    ])
    func blankLineCountsAgainstTheLimit(length: Int, isTogether: Bool) async throws {
        // Given
        let (first, second) = (String(repeating: "a", count: 5000), String(repeating: "b", count: length))
        let sut = ToolCallLedger(slots: FreeStepSlot(), telling: { _ in })
        await Self.add([("a", first), ("b", second)], to: sut)
        
        // When
        let answer = await sut.takeContext(endedBy: Self.use("c"), limit: 10_000)
        
        // Then
        #expect(answer == (isTogether ? "\(first)\n\n\(second)" : first))
    }
    
    @Test("an answer without a limit carries every text that waits")
    func answerWithoutLimitCarriesAll() async throws {
        // Given
        let (first, second) = (String(repeating: "a", count: 10_001), String(repeating: "b", count: 10_001))
        let sut = ToolCallLedger(slots: FreeStepSlot(), telling: { _ in })
        await Self.add([("a", first), ("b", second)], to: sut)
        
        // When
        let answer = await sut.takeContext(endedBy: Self.use("c"), limit: nil)
        
        // Then
        #expect(answer == "\(first)\n\n\(second)")
        #expect(await sut.unread(isFailed: false).isEmpty)
    }
    
    // MARK: - Public
    // MARK: - Private
    private static func use(_ id: String) -> ToolUse {
        ToolUse(id: id, name: "Bash", input: .null)
    }
    
    /// Each text returned at the call of its name, and the one of `handed` handed over as it is.
    private static func add(
        _ texts: [(id: String, text: String)],
        to ledger: ToolCallLedger,
        handing handed: String? = nil
    ) async {
        for (id, text) in texts {
            await ledger.add(AddedContext(invoke: UUID(), text: text), at: use(id))
            
            if id == handed { _ = await ledger.takeContext(endedBy: use(id), limit: 10_000) }
        }
    }
}
