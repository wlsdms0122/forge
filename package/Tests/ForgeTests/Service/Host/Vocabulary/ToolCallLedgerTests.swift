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
        
        let answer = await sut.takeContext(endedBy: Self.use("b"))
        
        // Then
        #expect(answer == nil)
        #expect(await sut.unread(isFailed: false).map(\.context.text) == ["late"])
        #expect(await sut.handedOver == ["a": "in time"])
        #expect(events.elements == [.contextAdded(Self.use("a"), "in time")])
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
            
            if id == handed { _ = await ledger.takeContext(endedBy: use(id)) }
        }
    }
}
