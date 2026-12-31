//
//  ProviderStatusCommandTests.swift
//  ForgeCLITests
//
//  Created by JSilver on 12/31/26.
//

@testable import Forge
@testable import ForgeCLI
import Testing

@Suite("ProviderStatusCommand Tests")
struct ProviderStatusCommandTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("renders grouped provider blocks with aligned notes, native fields, and errors")
    func rendersGroupedProviderBlocks() {
        // Given
        let result: JSONValue = [
            "providers": [
                [
                    "name": "claude",
                    "kind": "claude",
                    "installation": [
                        "state": "known",
                        "observed_at": "2026-12-31T04:47:55Z",
                        "installed": true,
                        "version": "2.1.358"
                    ],
                    "login": [
                        "state": "known",
                        "observed_at": "2026-12-31T04:47:55Z",
                        "logged_in": true,
                        "plan": "max_20x",
                        "expires_at": "2027-01-20T12:02:10Z"
                    ],
                    "quota": [
                        "state": "known",
                        "observed_at": "2026-12-31T04:45:50Z",
                        "groups": [
                            [
                                "windows": [
                                    [
                                        "window": "7d",
                                        "remaining": 0.11,
                                        "resets_at": "2027-01-02T01:00:00Z"
                                    ]
                                ]
                            ]
                        ],
                        "native": ["status": "allowed_warning"]
                    ]
                ],
                [
                    "name": "agy",
                    "kind": "agy",
                    "installation": [
                        "state": "known",
                        "observed_at": "2026-12-31T04:47:55Z",
                        "installed": true,
                        "version": "1.6.7"
                    ],
                    "login": ["state": "unsupported"],
                    "quota": [
                        "state": "known",
                        "observed_at": "2026-12-31T04:48:00Z",
                        "groups": [
                            [
                                "name": "Gemini Models",
                                "windows": [
                                    ["window": "5h", "remaining": 0.62, "resets_at": "2026-12-31T08:00:44Z"],
                                    ["window": "7d", "remaining": 0.91, "resets_at": "2027-01-07T03:00:44Z"]
                                ]
                            ],
                            [
                                "name": "Claude and GPT models",
                                "windows": [
                                    ["window": "5h", "remaining": 1],
                                    ["window": "7d", "remaining": 1]
                                ]
                            ]
                        ],
                        "error": [
                            "code": "timeout",
                            "message": "timed out after 10s",
                            "at": "2026-12-31T04:50:00Z"
                        ]
                    ]
                ],
                [
                    "name": "local",
                    "kind": "openai-compat",
                    "installation": ["state": "unsupported"],
                    "login": ["state": "unsupported"],
                    "quota": ["state": "unsupported"]
                ]
            ]
        ]
        
        // When
        let rendered = ProviderStatusCommand.text(of: result)
        
        // Then
        #expect(
            rendered == """
                claude  (claude)
                  version  2.1.358
                  login    yes  max_20x             expires 2027-01-20T12:02:10Z
                  quota                             seen 2026-12-31T04:45:50Z
                    7d       11%                    resets 2027-01-02T01:00:00Z
                    status  allowed_warning

                agy  (agy)
                  version  1.6.7
                  quota                             seen 2026-12-31T04:48:00Z
                    Gemini Models
                      5h   62%                      resets 2026-12-31T08:00:44Z
                      7d   91%                      resets 2027-01-07T03:00:44Z
                    Claude and GPT models
                      5h  100%
                      7d  100%
                  error    quota timeout

                local  (openai-compat)
                """
        )
    }
    
    @Test("renders missing installation, unknown sections, expired remaining, and empty provider list")
    func rendersEdgeStates() {
        // Given
        let result: JSONValue = [
            "providers": [
                [
                    "name": "claude",
                    "kind": "claude",
                    "installation": [
                        "state": "known",
                        "observed_at": "2026-12-31T04:47:55Z",
                        "installed": false
                    ],
                    "login": ["state": "unknown"],
                    "quota": ["state": "unknown"]
                ],
                [
                    "name": "expired",
                    "kind": "agy",
                    "installation": [
                        "state": "known",
                        "observed_at": "2026-12-31T04:47:55Z",
                        "installed": true,
                        "version": "1.6.7"
                    ],
                    "login": ["state": "unsupported"],
                    "quota": [
                        "state": "known",
                        "observed_at": "2026-12-31T04:00:00Z",
                        "groups": [
                            [
                                "name": "Gemini Models",
                                "windows": [
                                    ["window": "5h", "resets_at": "2026-12-31T04:30:00Z"]
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]
        
        // When
        let rendered = ProviderStatusCommand.text(of: result)
        let empty = ProviderStatusCommand.text(of: ["providers": []])
        
        // Then
        #expect(
            rendered == """
                claude  (claude)
                  version  missing
                  login    unknown
                  quota    unknown

                expired  (agy)
                  version  1.6.7
                  quota                             seen 2026-12-31T04:00:00Z
                    Gemini Models
                      5h     -                      resets 2026-12-31T04:30:00Z
                """
        )
        #expect(empty == "(no providers configured)")
    }
    
    // MARK: - Public
    // MARK: - Private
}
