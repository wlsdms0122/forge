//
//  AttachmentSample.swift
//  ForgeTests
//
//  Created by JSilver on 12/25/26.
//

@testable import Forge
import Foundation

/// The first bytes of a file of each kind, as one a program wrote begins.
enum AttachmentSample {
    // MARK: - Property
    static let png = bytes("\u{89}PNG\r\n\u{1A}\n\0\0\0\rIHDR")
    static let jpeg = bytes("\u{FF}\u{D8}\u{FF}\u{E0}\0\u{10}JFIF")
    static let gif = bytes("GIF89a@\0@\0")
    static let webP = bytes("RIFF$\0\0\0WEBPVP8L")
    static let tiff = bytes("MM\0*\0\00&")
    static let heic = bytes("\0\0\0\u{18}ftypheic\0\0\0\0mif1heic")
    static let bmp = bytes("BM60\0\0\0\0\0\06\0\0\0(\0\0\0@\0\0\0")
    static let pdf = bytes("%PDF-1.4\n1 0 obj")
    static let text = bytes("The word is LEMON.\n")
    
    // MARK: - Initializer
    // MARK: - Public
    static func data(of kind: AttachmentKind) -> Data {
        switch kind {
        case .png: png
        case .jpeg: jpeg
        case .gif: gif
        case .webP: webP
        case .tiff: tiff
        case .heic: heic
        case .bmp: bmp
        case .pdf: pdf
        case .unknown: text
        }
    }
    
    /// A byte for each scalar of the text, none past U+00FF.
    static func bytes(_ text: String) -> Data {
        Data(text.unicodeScalars.map { scalar in UInt8(scalar.value) })
    }
    
    // MARK: - Private
}
