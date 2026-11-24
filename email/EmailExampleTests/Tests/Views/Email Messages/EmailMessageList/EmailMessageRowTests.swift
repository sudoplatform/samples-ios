//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import XCTest
import SudoEmail
@testable import EmailExample

@MainActor
class EmailMessageRowTests: XCTestCase {

    // MARK: - Tests: Correspondents

    func test_correspondents_inbound_showsTheSenderWithTheirName() {
        let message = DataFactory.EmailSDK.generateEmailMessage(
            direction: .inbound,
            fromAddresses: [EmailAddressAndName(address: "from@example.com", displayName: "Sender")]
        )

        XCTAssertEqual(EmailMessageRow.correspondents(of: message), "From: Sender <from@example.com>")
    }

    func test_correspondents_inboundWithoutName_showsTheAddress() {
        let message = DataFactory.EmailSDK.generateEmailMessage(direction: .inbound, fromAddresses: [EmailAddressAndName(address: "from@example.com")])

        XCTAssertEqual(EmailMessageRow.correspondents(of: message), "From: from@example.com")
    }

    func test_correspondents_outbound_listsEveryRecipientByName() {
        let message = DataFactory.EmailSDK.generateEmailMessage(
            direction: .outbound,
            toAddresses: [EmailAddressAndName(address: "a@example.com", displayName: "A"), EmailAddressAndName(address: "b@example.com")]
        )

        XCTAssertEqual(EmailMessageRow.correspondents(of: message), "To: A, b@example.com")
    }

    // MARK: - Tests: Status Symbols

    func test_statusSymbols_none() {
        let message = DataFactory.EmailSDK.generateEmailMessage()

        XCTAssertEqual(EmailMessageRow.statusSymbols(of: message), [])
    }

    func test_statusSymbols_all() {
        let message = DataFactory.EmailSDK.generateEmailMessage(
            repliedTo: true,
            forwarded: true,
            hasAttachments: true,
            encryptionStatus: .ENCRYPTED
        )

        XCTAssertEqual(
            EmailMessageRow.statusSymbols(of: message),
            ["lock.fill", "paperclip", "arrowshape.turn.up.left", "arrowshape.turn.up.right"]
        )
    }
}
