//
//  InstallationReportingBackend.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// A backend that reports whether its executable is installed and its version.
protocol InstallationReportingBackend: Backend {
    func probeInstallation(timeout: Duration) async throws -> BackendInstallation
}
