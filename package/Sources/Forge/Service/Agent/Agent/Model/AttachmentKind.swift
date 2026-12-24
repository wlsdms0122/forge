//
//  AttachmentKind.swift
//  Forge
//
//  Created by JSilver on 12/25/26.
//

import Foundation

/// What a file handed to an agent is.
enum AttachmentKind: String, CaseIterable, Sendable {
    case png = "PNG"
    case jpeg = "JPEG"
    case gif = "GIF"
    case webP = "WebP"
    case tiff = "TIFF"
    case heic = "HEIC"
    case bmp = "BMP"
    case pdf = "PDF"
    /// One whose first bytes are of none of the others.
    case unknown
    
    // MARK: - Property
    private static let headerLength = 256
    /// The brands of a HEIF file whose image is HEVC.
    private static let heicBrands = ["heic", "heix", "heim", "heis"]
    /// The sizes of the headers a bitmap's pixels are described in.
    private static let bitmapHeaderSizes: Set<UInt8> = [12, 40, 52, 56, 64, 108, 124]
    
    var mediaType: String {
        switch self {
        case .png: "image/png"
        case .jpeg: "image/jpeg"
        case .gif: "image/gif"
        case .webP: "image/webp"
        case .tiff: "image/tiff"
        case .heic: "image/heic"
        case .bmp: "image/bmp"
        case .pdf: "application/pdf"
        case .unknown: "application/octet-stream"
        }
    }
    
    // MARK: - Initializer
    /// The kind the data's first bytes tell.
    init(of data: Data) {
        let bytes = [UInt8](data.prefix(Self.headerLength))
        
        self = Self.allCases.first { kind in kind.isTold(by: bytes) } ?? .unknown
    }
    
    // MARK: - Public
    // MARK: - Private
    private func isTold(by bytes: [UInt8]) -> Bool {
        switch self {
        case .png:
            return bytes.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        
        case .jpeg:
            return bytes.starts(with: [0xFF, 0xD8, 0xFF])
        
        case .gif:
            return bytes.starts(with: Array("GIF87a".utf8)) || bytes.starts(with: Array("GIF89a".utf8))
        
        case .webP:
            return bytes.starts(with: Array("RIFF".utf8)) && bytes.dropFirst(8).starts(with: Array("WEBP".utf8))
        
        case .tiff:
            return bytes.starts(with: [0x49, 0x49, 0x2A, 0x00]) || bytes.starts(with: [0x4D, 0x4D, 0x00, 0x2A])
        
        case .heic:
            return Self.brands(in: bytes).contains { brand in Self.heicBrands.contains(brand) }
        
        case .bmp:
            // A text may begin with "BM" too, so the header's size is read as well.
            return bytes.starts(with: Array("BM".utf8))
                && bytes.count >= 18
                && Self.bitmapHeaderSizes.contains(bytes[14])
                && bytes[15...17].allSatisfy { byte in byte == 0 }
        
        case .pdf:
            return bytes.starts(with: Array("%PDF-".utf8))
        
        case .unknown:
            return false
        }
    }
    
    /// The major and the compatible brands of the file type box an ISO media
    /// file begins with, whose first four bytes are its length.
    private static func brands(in bytes: [UInt8]) -> [String] {
        guard bytes.count >= 12, Array(bytes[4..<8]) == Array("ftyp".utf8) else { return [] }
        
        let length = bytes[0..<4].reduce(0) { length, byte in length << 8 | Int(byte) }
        let end = min(length, bytes.count)
        
        // The version of the major brand stands between it and the others.
        return ([8] + Array(stride(from: 16, to: end, by: 4)))
            .filter { start in start + 4 <= end }
            .map { start in String(decoding: bytes[start..<start + 4], as: UTF8.self) }
    }
}
