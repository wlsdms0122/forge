//
//  ReplacedFileTests.swift
//  ForgeServiceTests
//
//  Created by JSilver on 12/25/26.
//

@testable import ForgeService
import Foundation
import Testing
import TestSupport

@Suite("ReplacedFile Tests")
struct ReplacedFileTests {
    private struct Note: Codable, Equatable {
        // MARK: - Property
        let text: String
        let writtenAt: Date
        
        // MARK: - Initializer
        init(_ text: String) {
            self.text = text
            self.writtenAt = Date(timeIntervalSince1970: 60)
        }
        
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    private let directory: TemporaryDirectory
    
    // MARK: - Initializer
    init() throws {
        self.directory = try TemporaryDirectory()
    }
    
    // MARK: - Test
    @Test("a value reads back as it was written")
    func readsBack() throws {
        // Given
        let sut = try ReplacedFile<Note>(path: directory.path("note.json"), name: "note")
        let note = Note("first\nsecond")
        
        // When
        try sut.write(note)
        
        // Then
        #expect(try sut.read() == note)
    }
    
    @Test("where there is no file there is no value")
    func missingFileIsNil() throws {
        // Given
        let sut = try ReplacedFile<Note>(path: directory.path("note.json"), name: "note")
        
        // When
        let note = try sut.read()
        
        // Then
        #expect(note == nil)
    }
    
    @Test("a file that does not read is an error, and stays as it is", arguments: ["", "{\"text\": 1", "{}"])
    func unreadableFileIsLeft(text: String) throws {
        // Given
        let path = directory.path("note.json")
        try Data(text.utf8).write(to: URL(fileURLWithPath: path))
        let sut = try ReplacedFile<Note>(path: path, name: "note")
        
        // When
        let error = #expect(throws: ReplacedFileError.self) { try sut.read() }
        
        // Then
        #expect(error?.description.contains("the note at \(path) does not read") == true)
        #expect(try String(contentsOfFile: path, encoding: .utf8) == text)
    }
    
    @Test("what an interrupted write left beside the file is not read, and the next write goes through")
    func draftIsNotRead() throws {
        // Given
        let path = directory.path("note.json")
        let sut = try ReplacedFile<Note>(path: path, name: "note")
        let note = Note("first\nsecond")
        try sut.write(note)
        try Data("{\"rev".utf8).write(to: URL(fileURLWithPath: path + ".draft"))
        
        // When
        let read = try sut.read()
        try sut.write(Note("next"))
        
        // Then
        #expect(read == note)
        #expect(try sut.read() == Note("next"))
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.url.path).sorted()
        #expect(names == ["note.json", "note.json.lock"])
    }
    
    @Test("a file another holds is refused, and is free once that one is gone")
    func heldFileIsRefused() throws {
        // Given
        let path = directory.path("note.json")
        var holder: ReplacedFile<Note>? = try ReplacedFile(path: path, name: "note")
        try holder?.write(Note("kept"))
        
        // When
        let sut = Result { try ReplacedFile<Note>(path: path, name: "note") }
        holder = nil
        let next = try ReplacedFile<Note>(path: path, name: "note")
        
        // Then
        #expect(throws: ReplacedFileError.held(name: "note", path: path)) { try sut.get() }
        #expect(try next.read() == Note("kept"))
    }
    
    @Test("the file is its owner's alone")
    func fileIsPrivate() throws {
        // Given
        let path = directory.path("note.json")
        let sut = try ReplacedFile<Note>(path: path, name: "note")
        
        // When
        try sut.write(Note("next"))
        
        // Then
        let mode = try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }
    
    @Test("a place that takes no file is an error")
    func missingDirectoryIsError() {
        // Given
        let path = directory.path("none/note.json")
        
        // When
        let sut = Result { try ReplacedFile<Note>(path: path, name: "note") }
        
        // Then
        #expect(throws: ReplacedFileError.self) { try sut.get() }
    }
    
    // MARK: - Public
    // MARK: - Private
}
