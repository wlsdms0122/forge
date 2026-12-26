//
//  TakenLetter.swift
//  MailboxCLI
//
//  Created by JSilver on 12/26/26.
//

import Foundation
import Mailbox

/// A letter as its reader gets it: what started the author's run is left out.
struct TakenLetter: Codable {
    struct Source: Codable {
        // MARK: - Property
        let run: String?
        let root: String?
        let says: String?
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    private enum CodingKeys: String, CodingKey {
        case id
        case from
        case sentAt = "sent_at"
        case text
    }
    
    // MARK: - Property
    let id: LetterID
    let from: Source
    let sentAt: Date
    let text: String
    
    /// The UTF-16 units of its JSON in a list, the comma after it among them.
    var size: Int {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .withoutEscapingSlashes
        
        // Texts and a date, which always encode.
        let data = (try? encoder.encode(self)) ?? Data()
        
        return String(decoding: data, as: UTF8.self).utf16.count + 1
    }
    
    // MARK: - Initializer
    init(_ letter: Letter) {
        self.id = letter.id
        self.from = Source(
            run: letter.from.caller.run,
            root: letter.from.caller.root,
            says: letter.from.says
        )
        self.sentAt = letter.sentAt
        self.text = letter.text
    }
    
    // MARK: - Public
    // MARK: - Private
}
