//
//  ServiceSchema.swift
//  InboxCLI
//
//  Created by JSilver on 12/25/26.
//

/// The payloads the inbox takes, as `forge service describe inbox` shows them.
enum ServiceSchema {
    static let text = """
        {
          "description": "Holds the questions programs ask a person, and hands the answer back. \
        A payload is an object of one key, the kind, which holds its params: {\\"list\\": {}}.",
          "actions": [
            {
              "kind": "ask",
              "description": "Ask a person, and wait for the answer as long as the caller does.",
              "params": {
                "title": { "type": "string", "required": true, "description": "one line, what is asked" },
                "body": { "type": "string", "description": "what else there is to see" },
                "choices": {
                  "type": "[{id, title}]",
                  "required": true,
                  "description": "what to choose from; empty to be answered with a text"
                },
                "group": { "type": "string", "description": "the bundle the question belongs to" },
                "subject": {
                  "type": "string",
                  "description": "within the group, the same subject is the same question"
                }
              },
              "returns": { "choice": "string?", "text": "string?", "remembered": "boolean" }
            },
            {
              "kind": "list",
              "description": "The open questions, the latest closed ones and the answers remembered.",
              "returns": {
                "revision": "integer",
                "open": "[question]",
                "closed": "[question]",
                "remembered": "[answer]"
              }
            },
            {
              "kind": "wait",
              "description": "What list returns, once its revision is another than the one given.",
              "params": {
                "revision": { "type": "integer", "required": true, "description": "the revision already seen" }
              },
              "returns": {
                "revision": "integer",
                "open": "[question]",
                "closed": "[question]",
                "remembered": "[answer]"
              }
            },
            {
              "kind": "answer",
              "description": "Answer an open question. The first answer stands, \
        and none is taken from the run tree that asked.",
              "params": {
                "id": { "type": "string", "required": true, "description": "the question" },
                "choice": {
                  "type": "string",
                  "description": "the id of a choice, required where the question has choices"
                },
                "text": { "type": "string", "description": "required where the question has no choices" },
                "remember": {
                  "type": "boolean",
                  "description": "give the same answer to the same subject of the group from now on"
                }
              }
            },
            {
              "kind": "forget",
              "description": "Drop the answers remembered in a group.",
              "params": {
                "group": { "type": "string", "required": true, "description": "the group" },
                "subject": { "type": "string", "description": "this subject alone" }
              }
            }
          ]
        }
        """
}
