//
//  LoginReportingBackend.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// A backend that reports its login state without invoking a model.
protocol LoginReportingBackend: Backend {
    func probeLogin(timeout: Duration) async throws -> BackendLogin
}
