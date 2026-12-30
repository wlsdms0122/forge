//
//  ServiceAnswer.swift
//  JobCLI
//
//  Created by JSilver on 12/28/26.
//

import ForgeService
import Foundation

/// What the running service answers to one request.
struct ServiceAnswer {
    // MARK: - Property
    private let request: Request
    
    // MARK: - Initializer
    init(to request: Request) {
        self.request = request
    }
    
    // MARK: - Public
    func print<Result: Decodable>(asJSON: Bool, text: (Result) -> String) throws {
        let call = ServiceCall(to: JobService.name)
        
        if asJSON {
            FileHandle.standardOutput.write(try call(request))
        } else {
            Swift.print(text(try call(request, as: Result.self)))
        }
    }
    
    // MARK: - Private
}
