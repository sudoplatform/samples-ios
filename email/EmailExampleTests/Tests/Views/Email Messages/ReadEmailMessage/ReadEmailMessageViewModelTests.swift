//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import XCTest
import SudoEmail
@testable import EmailExample

@MainActor
class ReadEmailMessageViewModelTests: XCTestCase {

    // MARK: - Properties

    var testUtility: EmailExampleTestUtility!

    let emailAddress = DataFactory.EmailSDK.generateEmailAddress(id: "emailAddressId")

    // MARK: - Lifecycle

    override func setUp() {
        testUtility = EmailExampleTestUtility()
    }

    // MARK: - Helpers

    func makeInstanceUnderTest(
        folderId: String = "INBOX",
        subject: String? = "Test Message Subject",
        hasAttachments: Bool = false
    ) -> ReadEmailMessageViewModel {
        let emailMessage = DataFactory.EmailSDK.generateEmailMessage(
            id: "messageId",
            emailAddressId: "emailAddressId",
            folderId: folderId,
            fromAddresses: [.init(address: "from@test.org")],
            subject: subject,
            hasAttachments: hasAttachments
        )
        return ReadEmailMessageViewModel(emailMessage: emailMessage, emailAddress: emailAddress, scheduledAt: nil)
    }

    // MARK: - Tests: Loading

    func test_didAppear_loadsTheBody() async {
        testUtility.emailClient.getEmailMessageWithBodyResult = DataFactory.EmailSDK.generateEmailMessageWithBody(body: "Hello")
        let instanceUnderTest = makeInstanceUnderTest()

        await instanceUnderTest.didAppear()

        XCTAssertEqual(testUtility.emailClient.getEmailMessageWithBodyParameters?.id, "messageId")
        XCTAssertEqual(instanceUnderTest.body, "Hello")
        XCTAssertTrue(instanceUnderTest.isLoaded)
        XCTAssertNil(instanceUnderTest.composeRequest)
    }

    func test_didAppear_withMissingAttachments_presentsErrorAndCloses() async {
        testUtility.emailClient.getEmailMessageWithBodyResult = DataFactory.EmailSDK.generateEmailMessageWithBody()
        let instanceUnderTest = makeInstanceUnderTest(hasAttachments: true)

        await instanceUnderTest.didAppear()

        XCTAssertTrue(instanceUnderTest.showAlert)
        XCTAssertFalse(instanceUnderTest.isLoaded)
        instanceUnderTest.didDismissAlert()
        XCTAssertTrue(instanceUnderTest.shouldClose)
    }

    func test_didAppear_withDraft_opensItInCompose() async {
        let instanceUnderTest = makeInstanceUnderTest(folderId: "01234_DRAFTS")

        await instanceUnderTest.didAppear()

        XCTAssertTrue(testUtility.emailClient.getDraftEmailMessageCalled)
        XCTAssertEqual(testUtility.emailClient.getDraftEmailMessageParameter?.id, "messageId")
        XCTAssertEqual(instanceUnderTest.composeRequest?.input.draftEmailMessageId, "messageId")
        XCTAssertEqual(instanceUnderTest.composeRequest?.replyingMessageId, "messageId")
    }

    // MARK: - Tests: Reply and Forward

    func test_replyInput_addressesTheSenderAndQuotesTheBody() async {
        testUtility.emailClient.getEmailMessageWithBodyResult = DataFactory.EmailSDK.generateEmailMessageWithBody(body: "How does this look")
        let instanceUnderTest = makeInstanceUnderTest()
        await instanceUnderTest.didAppear()

        let input = instanceUnderTest.replyInput()

        XCTAssertEqual(input.to, "from@test.org")
        XCTAssertEqual(input.subject, "Re: Test Message Subject")
        XCTAssertTrue(input.body.contains("\n\n---------------\n\nHow does this look"))
        XCTAssertNil(input.draftEmailMessageId)
    }

    func test_replyInput_keepsAnExistingRePrefix() {
        XCTAssertEqual(makeInstanceUnderTest(subject: "Re: Hello").replyInput().subject, "Re: Hello")
    }

    func test_replyInput_forDraft_carriesOnEditingIt() async {
        let instanceUnderTest = makeInstanceUnderTest(folderId: "01234_DRAFTS", subject: "Re: Test Message Subject")
        await instanceUnderTest.didAppear()

        let input = instanceUnderTest.replyInput()

        XCTAssertEqual(input.draftEmailMessageId, "messageId")
        XCTAssertEqual(input.to, "to <to@example.com>")
        XCTAssertEqual(input.subject, " Test Message Subject")
        XCTAssertFalse(input.body.contains("---------------"))
    }

    func test_forwardInput_prefixesTheSubjectAndQuotesTheBody() async {
        testUtility.emailClient.getEmailMessageWithBodyResult = DataFactory.EmailSDK.generateEmailMessageWithBody(body: "How does THIS look")
        let instanceUnderTest = makeInstanceUnderTest()
        await instanceUnderTest.didAppear()

        let input = instanceUnderTest.forwardInput()

        XCTAssertEqual(input.subject, "Fwd: Test Message Subject")
        XCTAssertTrue(input.body.contains("\n\n---------------\n\nHow does THIS look"))
        XCTAssertEqual(input.to, "")
    }

    func test_didTapReplyAndForward_requestCompose() {
        let instanceUnderTest = makeInstanceUnderTest()

        instanceUnderTest.didTapReply()
        XCTAssertEqual(instanceUnderTest.composeRequest?.replyingMessageId, "messageId")
        XCTAssertNil(instanceUnderTest.composeRequest?.forwardingMessageId)

        instanceUnderTest.didTapForward()
        XCTAssertEqual(instanceUnderTest.composeRequest?.forwardingMessageId, "messageId")
        XCTAssertNil(instanceUnderTest.composeRequest?.replyingMessageId)
    }

    // MARK: - Tests: Block

    func test_didConfirmBlockSender_onSuccess_closesAfterTheAlert() async {
        let instanceUnderTest = makeInstanceUnderTest()

        await instanceUnderTest.didConfirmBlockSender()

        XCTAssertTrue(instanceUnderTest.showAlert)
        XCTAssertTrue(instanceUnderTest.alertMessage.contains("from@test.org"))
        instanceUnderTest.didDismissAlert()
        XCTAssertTrue(instanceUnderTest.shouldClose)
    }

    // MARK: - Tests: Formatting

    func test_format_includesTheDisplayNameWhenPresent() {
        XCTAssertEqual(ReadEmailMessageViewModel.format(EmailAddressAndName(address: "a@b.com", displayName: "A")), "A <a@b.com>")
        XCTAssertEqual(ReadEmailMessageViewModel.format(EmailAddressAndName(address: "a@b.com")), "a@b.com")
    }

    func test_plainText_stripsHtml() {
        XCTAssertEqual(ReadEmailMessageViewModel.plainText(fromHtml: "<p>Hello <b>there</b></p>")
            .trimmingCharacters(in: .whitespacesAndNewlines), "Hello there")
    }
}
