//
//  ServiceSchema.swift
//  MailboxCLI
//
//  Created by JSilver on 12/26/26.
//

/// The payloads the mailbox takes, as `forge service describe mailbox` shows them.
enum ServiceSchema {
    static let text = """
        {
          "description": "Holds letters under the name they are for, until someone takes them. \
        A payload is an object of one key, the kind, which holds its params: {\\"list\\": {}}.",
          "actions": [
            {
              "kind": "send",
              "description": "Leave a letter. The answer says that it is kept, not that it was read.",
              "params": {
                "to": {
                  "type": "string",
                  "required": true,
                  "description": "the name it is for, at most 1000 UTF-16 units"
                },
                "text": {
                  "type": "string",
                  "required": true,
                  "description": "at most 8000 UTF-16 units"
                },
                "name": { "type": "string", "description": "what the sender calls itself, as long at most" }
              },
              "returns": { "id": "string" }
            },
            {
              "kind": "take",
              "description": "Take the letters that wait under a name, the first sent first. One take gives \
        at most 9300 UTF-16 units of their JSON, and always one: `remaining` says how many still wait.",
              "params": {
                "name": { "type": "string", "required": true, "description": "the name they are for" }
              },
              "returns": { "letters": "[letter]", "remaining": "integer" }
            },
            {
              "kind": "list",
              "description": "The letters that wait, by name, and the latest delivered ones. Takes none.",
              "returns": { "waiting": "{name: [letter]}", "delivered": "[letter]" }
            }
          ]
        }
        """
}
