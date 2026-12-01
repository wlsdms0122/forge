//
//  EventsQuery.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation
import Warp

// The handlers an invoke takes under `on`, each under its event's name.
struct EventsQuery: Warp.Query {
    enum Parameters: Int, ParameterSet {
        case sessionStart
        case contextStart
        case turnStart
        case turnEnd
        case toolStart
        case toolEnd

        // MARK: - Property
        var declared: Parameter {
            Parameter(name: field, type: ForgeVocabulary.eventsFields[field] ?? .null)
        }

        // The field of `Forge.Events` the handler goes under, which the parameter is named after.
        var field: Warp.Name {
            switch self {
            case .sessionStart:
                "session_start"

            case .contextStart:
                "context_start"

            case .turnStart:
                "turn_start"

            case .turnEnd:
                "turn_end"

            case .toolStart:
                "tool_start"

            case .toolEnd:
                "tool_end"
            }
        }

        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }

    // MARK: - Property
    static let signature = Signature(
        of: Self.self,
        returns: .named(ForgeVocabulary.eventsType),
        constness: .const
    )

    // MARK: - Initializer
    // MARK: - Public
    func evaluate(_ question: Warp.Question<Self>) async throws -> Warp.Value {
        try Value.holding(
            Parameters.allCases.map { parameter in (name: parameter.field, value: question[parameter]) },
            named: ForgeVocabulary.eventsType
        )
    }

    // MARK: - Private
}
