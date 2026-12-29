//
//  RPCObjectTests.swift
//  ForgeTests
//
//  Created by JSilver on 2026-12-27.
//

@testable import Forge
import Testing

@Suite("RPCObject")
struct RPCObjectTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Lifecycle
    // MARK: - Test
    @Test("Reads a field by its type and leaves out a null one")
    func readsByType() throws {
        // Given
        let sut = RPCObject(["name": "a", "count": 1, "gone": .null], context: "m")
        
        // When
        // Then
        #expect(try sut.string("name") == "a")
        #expect(try sut.integer("count") == 1)
        #expect(try sut.string("gone") == nil)
        #expect(sut["gone"] == nil)
    }
    
    @Test("Refuses a field of another type by its name")
    func refusesAnotherType() {
        // Given
        let sut = RPCObject(["async": "true"], context: "m")
        
        // When
        let error = #expect(throws: ProtocolError.self) { try sut.bool("async") }
        
        // Then
        #expect(error?.message == "m: 'async' must be a bool")
    }
    
    @Test("Refuses a required text that is missing, empty or of another type")
    func refusesARequiredText() {
        for value in [JSONValue.null, "", 7] {
            // Given
            let sut = RPCObject(["name": value], context: "m")
            
            // When
            let error = #expect(throws: ProtocolError.self) { try sut.requiredText("name") }
            
            // Then
            #expect(error?.message == "m: 'name' (string) required")
        }
    }
    
    // MARK: - Public
    // MARK: - Private
}
