//
//  EventSink+Testing.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

import Foundation
@testable import Forge

extension EventSink {
    // A sink that only collects has no reader to end.
    func close() async {}

    func disconnect() async {}
}
