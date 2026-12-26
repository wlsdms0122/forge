//
//  WorkflowPoolWatchTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/26/26.
//

@testable import Forge
import Testing

@Suite("WorkflowPoolWatch Tests")
struct WorkflowPoolWatchTests {
    // MARK: - Property
    private let sut = WorkflowPool(maximumConcurrentSteps: 1)
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("Each change of a run's state is a change, and one that leaves the state as it was is none")
    func everyStateIsAChange() async throws {
        // Given
        let watch = await sut.watch(within: nil)
        var states: [String?] = []
        
        // When
        try await sut.register("r1")
        states.append(await sut.nextChange(of: watch.id)?.state.name)
        await sut.markStarted(runID: "r1")
        states.append(await sut.nextChange(of: watch.id)?.state.name)
        await sut.cancel(runID: "r1")
        states.append(await sut.nextChange(of: watch.id)?.state.name)
        await sut.cancel(runID: "r1")
        states.append(await sut.nextChange(of: watch.id)?.state.name)
        await sut.unregister(runID: "r1")
        states.append(await sut.nextChange(of: watch.id)?.state.name)
        
        // Then
        #expect(states == ["queued", "running", "cancelling", nil, "ended"])
    }
    
    @Test("A run that changed again before it was taken is one change, behind the runs that changed meanwhile")
    func laterChangeMovesBehind() async throws {
        // Given
        let watch = await sut.watch(within: nil)
        try await sut.register("parent")
        try await sut.register("child", under: "parent")
        
        // When
        await sut.markStarted(runID: "parent")
        await sut.unregister(runID: "child")
        await sut.unregister(runID: "parent")
        
        // Then
        let first = await sut.nextChange(of: watch.id)
        let second = await sut.nextChange(of: watch.id)
        #expect(first?.runID == "child" && first?.isEnded == true)
        #expect(second?.runID == "parent" && second?.isEnded == true)
        #expect(await sut.nextChange(of: watch.id) == nil)
    }
    
    @Test("A watch ends where the pool forgets an end it was not asked for, and one that took it goes on")
    func forgottenEndEndsTheWatch() async throws {
        // Given
        let behind = await sut.watch(within: nil)
        let elsewhere = await sut.watch(within: "other")
        let upToDate = await sut.watch(within: nil)
        
        // When
        for index in 0...1_024 {
            try await sut.register("r\(index)")
            await sut.unregister(runID: "r\(index)")
            
            while await sut.nextChange(of: upToDate.id) != nil {}
        }
        
        // Then
        for await _ in behind.changes {}
        #expect(await sut.nextChange(of: behind.id) == nil)
        try await sut.register("other")
        #expect(await sut.nextChange(of: elsewhere.id)?.runID == "other")
        #expect(await sut.nextChange(of: upToDate.id)?.runID == "other")
    }
    
    // MARK: - Public
    // MARK: - Private
}
