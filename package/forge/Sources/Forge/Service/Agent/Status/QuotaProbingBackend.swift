//
//  QuotaProbingBackend.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// A backend whose quota can be probed directly by running a command.
protocol QuotaProbingBackend: QuotaReportingBackend {
    func probeQuota(timeout: Duration) async throws -> QuotaSnapshot
}
