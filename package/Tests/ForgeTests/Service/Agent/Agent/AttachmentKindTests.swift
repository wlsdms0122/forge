//
//  AttachmentKindTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/25/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("AttachmentKind Tests")
struct AttachmentKindTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("a file's first bytes tell its kind, whatever its name says", arguments: AttachmentKind.allCases)
    func firstBytesTellTheKind(kind: AttachmentKind) {
        // Given
        let data = AttachmentSample.data(of: kind)
        
        // When
        let sut = Forge.Attachment(path: "shot/misnamed.txt", data: data)
        
        // Then
        #expect(sut.kind == kind)
    }
    
    @Test("the other spellings of a kind are told too", arguments: [
        ("GIF87a", AttachmentKind.gif),
        ("II*\0\u{08}", .tiff),
        // The major brand is the family's, and a compatible one the image's.
        ("\0\0\0\u{18}ftypmif1\0\0\0\0mif1heic", .heic)
    ])
    func otherSpellingsAreTold(written: String, kind: AttachmentKind) {
        // Given
        let data = AttachmentSample.bytes(written)
        
        // When
        let sut = AttachmentKind(of: data)
        
        // Then
        #expect(sut == kind)
    }
    
    @Test("a file that only begins like one of a kind is of none", arguments: [
        "",
        "BMW is a make of car.\n",
        "RIFF$}\0\0WAVEfmt ",
        "\0\0\0\u{18}ftypisom\0\0\0\0isommp42",
        // The brand stands past the end of its box.
        "\0\0\0\u{14}ftypmif1\0\0\0\0mif1heic"
    ])
    func lookalikesAreUnknown(written: String) {
        // Given
        let data = AttachmentSample.bytes(written)
        
        // When
        let sut = AttachmentKind(of: data)
        
        // Then
        #expect(sut == .unknown)
    }
    
    // MARK: - Public
    // MARK: - Private
}
