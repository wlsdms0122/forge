//
//  WorkflowEventBusTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/28/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("WorkflowEventBus Tests")
struct WorkflowEventBusTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("A follower's queue takes the events of its run and of those below it, and of no other")
    func followerTakesItsSubtree() async throws {
        // Given
        let sut = WorkflowEventBus()
        let (token, queue) = await sut.follow(RunSubtree(of: "top", rootID: "root"), limit: .max) {}
        let events = [
            Self.event(of: "root", root: "root"),
            Self.event(of: "top", under: "root", root: "root"),
            Self.event(of: "beside", under: "root", root: "root"),
            Self.event(of: "child", under: "top", root: "root"),
            Self.event(of: "apart", under: "child", root: "root", isAsync: true),
            Self.event(of: "deep", under: "apart", root: "root"),
            Self.event(of: "top", root: "elsewhere")
        ]
        
        // When
        for event in events { await sut.publish(event) }
        await sut.unsubscribe(token)
        
        // Then
        var told: [String] = []
        var unawaited: [String] = []
        
        while let entry = await queue.next() {
            told.append(entry.event.runID)
            if entry.placement == .unawaited { unawaited.append(entry.event.runID) }
        }
        
        #expect(told == ["top", "child", "apart", "deep"])
        #expect(unawaited == ["apart", "deep"])
    }
    
    @Test("A follower that reads nothing is given up at the limit, and whoever else listens is told on")
    func stalledFollowerIsGivenUp() async throws {
        // Given
        let sut = WorkflowEventBus()
        let (overflows, overflowed) = AsyncStream<Void>.makeStream()
        let (_, everything) = await sut.subscribe()
        let (_, queue) = await sut.follow(RunSubtree(of: "top", rootID: "top"), limit: 100_000) { overflowed.yield() }
        let event = Self.event(of: "top", root: "top", text: String(repeating: "x", count: 10_000))
        
        // When
        for _ in 0..<50 { await sut.publish(event) }
        
        // Then
        for await _ in overflows { break }
        #expect(queue.isOverflowed)
        #expect(await queue.next() == nil)
        #expect(await sut.subscriberCount == 1)
        
        var count = 0
        for await _ in everything {
            count += 1
            if count == 50 { break }
        }
        #expect(count == 50)
    }
    
    @Test("A follower that keeps up is told of events that are each larger than the limit")
    func largeEventsReachWhoKeepsUp() async throws {
        // Given
        let sut = WorkflowEventBus()
        let (_, queue) = await sut.follow(RunSubtree(of: "top", rootID: "top"), limit: 1_000) {}
        let event = Self.event(of: "top", root: "top", text: String(repeating: "x", count: 10_000))
        
        for _ in 0..<5 {
            // When
            await sut.publish(event)
            
            // Then
            #expect(await queue.next()?.event.text?.count == 10_000)
        }
        
        #expect(!queue.isOverflowed)
    }
    
    // MARK: - Public
    // MARK: - Private
    private static func event(
        of runID: String,
        under parentRunID: String? = nil,
        root rootID: String,
        isAsync: Bool = false,
        text: String? = nil
    ) -> WorkflowEvent {
        WorkflowEvent(
            kind: .agentMessage,
            runID: runID,
            workflowName: "w.yaml",
            text: text,
            rootID: rootID,
            parentRunID: parentRunID,
            asyncDispatch: isAsync
        )
    }
}
