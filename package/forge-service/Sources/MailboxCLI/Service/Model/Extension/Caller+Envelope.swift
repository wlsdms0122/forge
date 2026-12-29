//
//  Caller+Envelope.swift
//  MailboxCLI
//
//  Created by JSilver on 12/26/26.
//

import ForgeService
import Mailbox

extension Caller {
    init(_ sender: ForgeService.Sender) {
        self.init(
            run: sender.runID.isEmpty ? nil : sender.runID,
            root: sender.rootID,
            origin: Mailbox.Origin(kind: sender.origin.kind, id: sender.origin.id)
        )
    }
}
