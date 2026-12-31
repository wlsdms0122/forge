//
//  QuotaReportingBackend.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// A backend that reports quota buckets, either passively from turns or by active probing.
protocol QuotaReportingBackend: Backend {}
