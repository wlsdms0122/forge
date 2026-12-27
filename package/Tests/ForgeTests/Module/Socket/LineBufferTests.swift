//
//  LineBufferTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("LineBuffer Tests")
struct LineBufferTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("broken UTF-8 frames are passed up, not swallowed")
    func invalidUTF8FrameIsYieldedNotDropped() {
        // Given
        var buffer = LineBuffer()
        var data = Data([0xFF, 0xFE, 0xFF])
        data.append(0x0a)
        data.append(contentsOf: Array(#"{"id":"1"}"#.utf8))
        data.append(0x0a)
        
        // When
        let frames = buffer.append(data)
        
        // Then
        #expect(frames.count == 2, "invalid-UTF-8 frame was silently dropped during framing")
        #expect(frames[0] == Data([0xFF, 0xFE, 0xFF]))
        #expect(String(data: frames[0], encoding: .utf8) == nil, "frame[0] should indeed be non-UTF-8")
    }
    
    @Test("trims CRLF and reassembles chunks that arrive split")
    func cRLFTrimAndSplitChunkReassembly() {
        // Given
        var buffer = LineBuffer()
        
        // When
        let unended = buffer.append(Data("ab".utf8))
        let ended = buffer.append(Data("c\r\n".utf8))
        
        // Then
        #expect(unended.count == 0, "no newline yet → no frame")
        #expect(ended == [Data("abc".utf8)], "\\r\\n trim / reassembly broke")
    }
    
    @Test("lines are the same however the bytes that hold them are cut", arguments: [1, 2, 3, 7, 100])
    func cutsDoNotChangeLines(size: Int) {
        // Given
        let bytes = Data("first\r\n\na longer second line\nthe third\n\r\nleft".utf8)
        var sut = LineBuffer()
        
        // When
        var lines: [Data] = []
        
        for start in stride(from: 0, to: bytes.count, by: size) {
            lines += sut.append(bytes[start..<min(start + size, bytes.count)])
        }
        
        lines += sut.append(Data("over\n".utf8))
        
        // Then
        #expect(lines.map { line in String(decoding: line, as: UTF8.self) } == ["first", "", "a longer second line", "the third", "", "leftover"])
    }
    
    @Test("non-UTF-8 frames are rejected, not silently passed along")
    func decodeRejectsNonUTF8FrameLoudly() {
        // Given
        let frame = Data([0xFF, 0xFE, 0xFF])
        
        // When
        // Then
        #expect(throws: (any Error).self, "non-UTF-8 frame must throw so the caller logs rpc.malformed") {
            try RPCRequest.decode(frame)
        }
    }
    
    @Test("a valid frame is parsed as-is")
    func decodeParsesValidFrame() throws {
        // Given
        let frame = Data(#"{"id":"1","method":"ping","params":{}}"#.utf8)
        
        // When
        let request = try RPCRequest.decode(frame)
        
        // Then
        #expect(request.id == "1")
        #expect(request.method == "ping")
    }
    
    // MARK: - Public
    // MARK: - Private
}
