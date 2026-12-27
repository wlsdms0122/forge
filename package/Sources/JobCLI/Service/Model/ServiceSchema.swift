//
//  ServiceSchema.swift
//  JobCLI
//
//  Created by JSilver on 12/28/26.
//

/// What the service takes, as `forge service describe job` shows it.
enum ServiceSchema {
    static let text = """
        {
          "description": "Keeps tickets of work that outlives the sessions that do it. \
        A payload is an object of one key, the kind, which holds its params: {\\"list\\": {}}. \
        A status is one of todo, doing, blocked, done, dropped.",
          "actions": [
            {
              "kind": "create",
              "description": "Make a ticket. Answers its id.",
              "params": {
                "title": { "type": "string", "required": true, "description": "what the work is, in a line" },
                "brief": { "type": "string", "description": "what is to be done" },
                "refs": { "type": "[string | {ref, note?}]", "description": "what to read for it" },
                "plan": { "type": "[string | {id?, desc, status?}]", "description": "the steps, numbered from 1" },
                "status": { "type": "string", "description": "how far it has come" },
                "parent_job": { "type": "string", "description": "the id of the ticket it is a part of" },
                "id": { "type": "string", "description": "made where it is left out" }
              }
            },
            {
              "kind": "show",
              "description": "Answers the ticket as job, the runs that go on it as active, and its children.",
              "params": {
                "id": { "type": "string", "required": true }
              }
            },
            {
              "kind": "list",
              "description": "Answers the tickets that have all that is written, the one last updated first.",
              "params": {
                "status": { "type": "string" },
                "ref": { "type": "string", "description": "one of its refs" },
                "parent_job": { "type": "string" }
              }
            },
            {
              "kind": "update",
              "description": "Write on a ticket, all of it or nothing. What is left out stays. The run that asks takes the ticket up.",
              "params": {
                "id": { "type": "string", "required": true },
                "note": { "type": "string", "description": "added as a comment" },
                "brief": { "type": "string" },
                "ref": { "type": "string | {ref, note?}", "description": "added to the refs" },
                "item": {
                  "type": "{id, desc?, status?}",
                  "description": "an item of the plan by its number, added where there is none"
                },
                "status": { "type": "string" }
              }
            },
            {
              "kind": "delete",
              "description": "Take a ticket away. One that has children is refused.",
              "params": {
                "id": { "type": "string", "required": true }
              }
            }
          ]
        }
        """
}
