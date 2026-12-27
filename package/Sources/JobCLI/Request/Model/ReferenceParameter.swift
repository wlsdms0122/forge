//
//  ReferenceParameter.swift
//  JobCLI
//
//  Created by JSilver on 12/28/26.
//

import ForgeService
import Job

/// A reference as a request writes it: a text is one without a note.
struct ReferenceParameter: Decodable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case address = "ref"
        case note
    }
    
    // MARK: - Property
    let value: Reference
    
    // MARK: - Initializer
    init(from decoder: any Decoder) throws {
        if let address = try? decoder.singleValueContainer().decode(String.self) {
            self.value = Reference(address: address)
            
            return
        }
        
        let container = try decoder.container(knowing: CodingKeys.self)
        
        self.value = Reference(
            address: try container.decode(String.self, forKey: .address),
            note: try container.decodeIfPresent(String.self, forKey: .note)
        )
    }
    
    // MARK: - Public
    // MARK: - Private
}
