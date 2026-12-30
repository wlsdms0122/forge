//
//  Sender+Envelope.swift
//  InboxCLI
//
//  Created by JSilver on 12/26/26.
//

import ForgeService
import Inbox

extension Inbox.Sender {
    init(_ sender: ForgeService.Sender) {
        self.init(
            runID: sender.runID,
            rootID: sender.rootID,
            origin: Inbox.Origin(kind: sender.origin.kind, id: sender.origin.id)
        )
    }
}
