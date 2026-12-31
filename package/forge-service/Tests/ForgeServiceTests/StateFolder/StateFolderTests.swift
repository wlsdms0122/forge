//
//  StateFolderTests.swift
//  ForgeServiceTests
//
//  Created by JSilver on 12/31/26.
//

import ForgeService
import Testing

@Suite("State Folder Tests")
struct StateFolderTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Lifecycle
    // MARK: - Test
    @Test("what is kept is in the folder the environment names")
    func pathIsInTheFolderOfTheEnvironment() throws {
        // Given
        let sut = try #require(StateFolder(environment: ["FORGE_STATE": "/home/x/state"]))
        
        // When
        let path = sut.path(of: "mailbox.json")
        
        // Then
        #expect(path == "/home/x/state/mailbox.json")
    }
    
    @Test("there is no folder where the environment names none", arguments: [[:], ["FORGE_STATE": ""]])
    func noFolderWithoutOneInTheEnvironment(_ environment: [String: String]) {
        // Given
        // When
        let sut = StateFolder(environment: environment)
        
        // Then
        #expect(sut == nil)
    }
    
    // MARK: - Public
    // MARK: - Private
}
