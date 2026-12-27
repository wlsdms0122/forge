//
//  WorkFailure.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

/// A failure whose cause is outside Forge: in what was run, or in what it
/// reached. A child run that ends in one failed at its work, which the `catch`
/// of its parent may take.
protocol WorkFailure: ForgeError {}
