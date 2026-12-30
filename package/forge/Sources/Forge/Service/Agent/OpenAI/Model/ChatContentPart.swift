//
//  ChatContentPart.swift
//  Forge
//
//  Created by JSilver on 12/25/26.
//

import Foundation

/// One part of a message's content, written as the endpoint reads it.
enum ChatContentPart: Sendable, Equatable, Codable {
    private struct ImageURL: Codable {
        // MARK: - Property
        let url: String
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    private enum Kind: String, Codable {
        case text
        case imageURL = "image_url"
    }
    
    private enum CodingKeys: String, CodingKey {
        case type
        case text
        case imageURL = "image_url"
    }
    
    case text(String)
    case imageURL(String)
    
    // MARK: - Property
    // MARK: - Initializer
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        switch try container.decode(Kind.self, forKey: .type) {
        case .text:
            self = .text(try container.decode(String.self, forKey: .text))
        
        case .imageURL:
            self = .imageURL(try container.decode(ImageURL.self, forKey: .imageURL).url)
        }
    }
    
    // MARK: - Public
    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        switch self {
        case let .text(text):
            try container.encode(Kind.text, forKey: .type)
            try container.encode(text, forKey: .text)
        
        case let .imageURL(url):
            try container.encode(Kind.imageURL, forKey: .type)
            try container.encode(ImageURL(url: url), forKey: .imageURL)
        }
    }
    
    // MARK: - Private
}
