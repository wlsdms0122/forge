//
//  UserHomeTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("UserHome Tests")
struct UserHomeTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("The home is the folder HOME names")
    func homeIsTheOneNamed() {
        // Given
        let environment = ["HOME": "/users/ember"]
        
        // When
        let sut = UserHome(environment: environment)
        
        // Then
        #expect(sut.folder.path == "/users/ember")
    }
    
    @Test("The home is the account's where HOME is unset or empty", arguments: [[:], ["HOME": ""]])
    func homeIsTheAccounts(environment: [String: String]) {
        // Given
        let account = FileManager.default.homeDirectoryForCurrentUser.path
        
        // When
        let sut = UserHome(environment: environment)
        
        // Then
        #expect(sut.folder.path == account)
        #expect(sut.expand("~/work") == account + "/work")
    }
    
    @Test(
        "A tilde is replaced only as the first part of a path",
        arguments: [
            ("~", "/users/ember"),
            ("~/", "/users/ember"),
            ("~/work/a.yaml", "/users/ember/work/a.yaml"),
            ("~root/work", "/var/root/work"),
            ("/work/~", "/work/~"),
            ("work/~/a", "work/~/a")
        ]
    )
    func tildeIsReplaced(path: String, expected: String) {
        // Given
        let sut = UserHome(environment: ["HOME": "/users/ember"])
        
        // When
        let expanded = sut.expand(path)
        
        // Then
        #expect(expanded == expected)
    }
    
    // MARK: - Public
    // MARK: - Private
}
