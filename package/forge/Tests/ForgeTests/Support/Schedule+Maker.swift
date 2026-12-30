//
//  Schedule+Maker.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

@testable import Forge
import Foundation

extension Schedule {
    // MARK: - Initializer
    /// One a run made.
    init(
        id: String,
        workflow: String,
        trigger: Trigger,
        concurrency: ConcurrencyPolicy = .queue,
        inputs: [String: JSONValue]? = nil,
        spec: [String: JSONValue]? = nil
    ) {
        self.init(
            id: id,
            workflow: workflow,
            trigger: trigger,
            concurrency: concurrency,
            inputs: inputs,
            spec: spec,
            maker: "cli:make.yaml"
        )
    }
    
    // MARK: - Public
    // MARK: - Private
}
