//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import XCTest
@testable import SudoEmail
import UniformTypeIdentifiers
@testable import EmailExample

@MainActor
class SendEmailMessageViewModelTests: XCTestCase {

    // MARK: - Properties

    var testUtility: EmailExampleTestUtility!

    let emailAddress = DataFactory.EmailSDK.generateEmailAddress(id: "emailAddressId", address: "me@example.com")

    // MARK: - Lifecycle

    override func setUp() {
        testUtility = EmailExampleTestUtility()
        testUtility.emailClient.sendEmailMessageResult = SendEmailMessageResult(id: "sentId", createdAt: Date())
        testUtility.emailClient.sendEmailMessageViaAliasResult = SendEmailMessageResult(id: "sentAliasedId", createdAt: Date())
    }

    // MARK: - Helpers

    func makeInstanceUnderTest(
        inputData: SendEmailInputData? = nil,
        replyingMessageId: String? = nil,
        forwardingMessageId: String? = nil
    ) -> SendEmailMessageViewModel {
        SendEmailMessageViewModel(
            emailAddress: emailAddress,
            inputData: inputData,
            replyingMessageId: replyingMessageId,
            forwardingMessageId: forwardingMessageId
        )
    }

    func draft(id: String = "draftId", aliasId: String? = nil, scheduledAt: Date? = nil) -> SendEmailInputData {
        SendEmailInputData(
            draftEmailMessageId: id,
            to: "to@test.org",
            subject: "Draft Subject",
            body: "Draft Body",
            scheduledAt: scheduledAt,
            emailAliasId: aliasId
        )
    }

    func publicInfo(for address: String) -> EmailAddressPublicInfo {
        EmailAddressPublicInfo(
            emailAddress: address,
            keyId: "keyId",
            publicKeyDetails: EmailAddressPublicKey(publicKey: "publicKey", keyFormat: .rsaPublicKey, algorithm: "RSAEncryptionOAEPAESCBC")
        )
    }

    // MARK: - Tests: Initial State

    func test_init_newMessage_startsWithTheSignature() {
        let instanceUnderTest = makeInstanceUnderTest()

        XCTAssertEqual(instanceUnderTest.body, SendEmailMessageViewModel.signature)
        XCTAssertTrue(instanceUnderTest.isEmpty)
        XCTAssertFalse(instanceUnderTest.isSendEnabled)
        XCTAssertFalse(instanceUnderTest.isDraft)
    }

    func test_init_withInputData_fillsTheForm() {
        let instanceUnderTest = makeInstanceUnderTest(inputData: draft(aliasId: "aliasId", scheduledAt: Date()))

        XCTAssertEqual(instanceUnderTest.to, "to@test.org")
        XCTAssertEqual(instanceUnderTest.subject, "Draft Subject")
        XCTAssertEqual(instanceUnderTest.body, "Draft Body")
        XCTAssertEqual(instanceUnderTest.selectedAliasId, "aliasId")
        XCTAssertTrue(instanceUnderTest.isDraft)
        XCTAssertTrue(instanceUnderTest.isScheduled)
        XCTAssertTrue(instanceUnderTest.isSendEnabled)
    }

    // MARK: - Tests: Addresses

    func test_addresses_splitsAndTrims() {
        let addresses = SendEmailMessageViewModel.addresses(from: "hi@example.com, hello@example.com,")

        XCTAssertEqual(addresses.map(\.address), ["hi@example.com", "hello@example.com"])
    }

    func test_isValidEmail() {
        for address in ["hello@example.com", "hi+me@example.com", "yay@subdomain.example.com", "Hello <hello@example.com>", "Hi Me <hi+me@example.com>"] {
            XCTAssertTrue(SendEmailMessageViewModel.isValidEmail(address), "\(address) should be valid")
        }
        for address in [
            "invalidAddress",
            "almostvalid@address.com@a",
            "Hello hello@example.com",
            "Hi Me <hi+me@example.com",
            "Oi Oi Oi yay@subdomain.example.com>",
            "Display Name Only",
            "GoodName BadAddress <almostvalid@address.com@a>"
        ] {
            XCTAssertFalse(SendEmailMessageViewModel.isValidEmail(address), "\(address) should be invalid")
        }
    }

    func test_isValidAddressList() {
        XCTAssertTrue(SendEmailMessageViewModel.isValidAddressList("hello@example.com, hi+me@example.com,yay@subdomain.example.com"))
        XCTAssertFalse(SendEmailMessageViewModel.isValidAddressList("invalidAddress,almostvalid@address.com@a"))
        XCTAssertFalse(SendEmailMessageViewModel.isValidAddressList(""))
    }

    // MARK: - Tests: Encryption

    func test_checkEncryption_whenEveryRecipientSupportsIt_isEncrypted() async {
        testUtility.emailClient.lookupEmailAddressesPublicInfoResult = [publicInfo(for: "a@sudomail.com"), publicInfo(for: "b@sudomail.com")]
        let instanceUnderTest = makeInstanceUnderTest()
        instanceUnderTest.to = "a@sudomail.com"
        instanceUnderTest.cc = "b@sudomail.com"

        await instanceUnderTest.checkEncryption()

        XCTAssertEqual(testUtility.emailClient.lookupEmailAddressesPublicInfoParameter?.emailAddresses, ["a@sudomail.com", "b@sudomail.com"])
        XCTAssertTrue(instanceUnderTest.isEndToEndEncrypted)
    }

    func test_checkEncryption_whenARecipientDoesNotSupportIt_isNotEncrypted() async {
        testUtility.emailClient.lookupEmailAddressesPublicInfoResult = [publicInfo(for: "a@sudomail.com")]
        let instanceUnderTest = makeInstanceUnderTest()
        instanceUnderTest.to = "a@sudomail.com, someone@gmail.com"

        await instanceUnderTest.checkEncryption()

        XCTAssertFalse(instanceUnderTest.isEndToEndEncrypted)
    }

    func test_checkEncryption_withInvalidOrNoRecipients_doesNotLookUp() async {
        let instanceUnderTest = makeInstanceUnderTest()

        await instanceUnderTest.checkEncryption()
        instanceUnderTest.to = "not an address"
        await instanceUnderTest.checkEncryption()

        XCTAssertFalse(testUtility.emailClient.lookupEmailAddressesPublicInfoCalled)
        XCTAssertFalse(instanceUnderTest.isEndToEndEncrypted)
    }

    // MARK: - Tests: Aliases

    func test_loadAliases_keepsTheAddressesEnabledAliasesOnly() async {
        let matching = DataFactory.EmailSDK.generateEmailAlias(realAddress: "me@example.com", status: .enabled)
        let otherAddress = DataFactory.EmailSDK.generateEmailAlias(realAddress: "other@example.com", status: .enabled)
        let disabled = DataFactory.EmailSDK.generateEmailAlias(realAddress: "me@example.com", status: .disabled)
        testUtility.emailClient.listEmailAliasesForOwnerResult = ListOutput<EmailAlias>(items: [matching, otherAddress, disabled])
        let instanceUnderTest = makeInstanceUnderTest()

        await instanceUnderTest.loadAliases()

        XCTAssertEqual(instanceUnderTest.aliases.map(\.id), [matching.id])
    }

    func test_loadAliases_whenAliasesAreNotEnabled_doesNotRequestThem() async {
        testUtility.emailClient.getConfigurationDataResult = DataFactory.EmailSDK.generateConfigurationData(emailAliasesEnabled: false)
        let instanceUnderTest = makeInstanceUnderTest(inputData: draft(aliasId: "savedAliasId"))

        await instanceUnderTest.loadAliases()

        XCTAssertFalse(testUtility.emailClient.listEmailAliasesForOwnerCalled)
        XCTAssertTrue(instanceUnderTest.aliases.isEmpty)
        XCTAssertNil(instanceUnderTest.selectedAliasId)
    }

    func test_loadAliases_keepsTheDraftsAlias() async {
        let alias = DataFactory.EmailSDK.generateEmailAlias(id: "savedAliasId", realAddress: "me@example.com", status: .enabled)
        testUtility.emailClient.listEmailAliasesForOwnerResult = ListOutput<EmailAlias>(items: [alias])
        let instanceUnderTest = makeInstanceUnderTest(inputData: draft(aliasId: "savedAliasId"))

        await instanceUnderTest.loadAliases()

        XCTAssertEqual(instanceUnderTest.selectedAlias?.id, "savedAliasId")
    }

    func test_loadAliases_dropsAnAliasThatNoLongerExists() async {
        testUtility.emailClient.listEmailAliasesForOwnerResult = ListOutput<EmailAlias>(items: [])
        let instanceUnderTest = makeInstanceUnderTest(inputData: draft(aliasId: "goneAliasId"))

        await instanceUnderTest.loadAliases()

        XCTAssertNil(instanceUnderTest.selectedAliasId)
    }

    // MARK: - Tests: Send

    func test_didTapSend_sendsFromTheEmailAddress() async {
        let instanceUnderTest = makeInstanceUnderTest(replyingMessageId: "replyingId")
        instanceUnderTest.to = "to@test.org"
        instanceUnderTest.subject = "Subject"
        instanceUnderTest.body = "Body"

        await instanceUnderTest.didTapSend()

        let parameters = testUtility.emailClient.sendEmailMessageParameters
        XCTAssertEqual(parameters?.senderEmailAddressId, "emailAddressId")
        XCTAssertEqual(parameters?.emailMessageHeader.from.address, "me@example.com")
        XCTAssertEqual(parameters?.emailMessageHeader.to.map(\.address), ["to@test.org"])
        XCTAssertEqual(parameters?.emailMessageHeader.subject, "Subject")
        XCTAssertEqual(parameters?.body, "Body")
        XCTAssertEqual(parameters?.replyingMessageId, "replyingId")
        XCTAssertNil(parameters?.forwardingMessageId)
        XCTAssertFalse(testUtility.emailClient.deleteDraftEmailMessagesCalled)
        XCTAssertTrue(instanceUnderTest.isFinished)
    }

    func test_didTapSend_forwardsWithTheMessageId() async {
        let instanceUnderTest = makeInstanceUnderTest(forwardingMessageId: "forwardingId")
        instanceUnderTest.to = "to@test.org"

        await instanceUnderTest.didTapSend()

        XCTAssertEqual(testUtility.emailClient.sendEmailMessageParameters?.forwardingMessageId, "forwardingId")
    }

    func test_didTapSend_draft_deletesTheDraft() async {
        let instanceUnderTest = makeInstanceUnderTest(inputData: draft(id: "sentDraftId"))

        await instanceUnderTest.didTapSend()

        XCTAssertTrue(testUtility.emailClient.sendEmailMessageCalled)
        XCTAssertEqual(testUtility.emailClient.deleteDraftEmailMessagesParameter?.ids, ["sentDraftId"])
        XCTAssertTrue(instanceUnderTest.isFinished)
    }

    func test_didTapSend_asAlias_sendsViaTheAliasAndDeletesTheDraft() async {
        let alias = DataFactory.EmailSDK.generateEmailAlias(id: "aliasId", aliasAddress: "alias@example.com", realAddress: "me@example.com")
        testUtility.emailClient.listEmailAliasesForOwnerResult = ListOutput<EmailAlias>(items: [alias])
        let instanceUnderTest = makeInstanceUnderTest(inputData: draft())
        await instanceUnderTest.loadAliases()
        instanceUnderTest.selectedAliasId = "aliasId"

        await instanceUnderTest.didTapSend()

        XCTAssertFalse(testUtility.emailClient.sendEmailMessageCalled)
        XCTAssertEqual(testUtility.emailClient.sendEmailMessageViaAliasParameter?.senderAliasId, "aliasId")
        XCTAssertEqual(testUtility.emailClient.sendEmailMessageViaAliasParameter?.emailMessageHeader.from.address, "alias@example.com")
        XCTAssertEqual(testUtility.emailClient.deleteDraftEmailMessagesParameter?.emailAliasId, "aliasId")
    }

    func test_didTapSend_withInvalidRecipients_presentsErrorWithoutSending() async {
        let instanceUnderTest = makeInstanceUnderTest()
        instanceUnderTest.to = "to@test.org"
        instanceUnderTest.cc = "not an address"

        await instanceUnderTest.didTapSend()

        XCTAssertFalse(testUtility.emailClient.sendEmailMessageCalled)
        XCTAssertTrue(instanceUnderTest.showAlert)
        XCTAssertTrue(instanceUnderTest.alertMessage.contains("Cc"))
        XCTAssertFalse(instanceUnderTest.isFinished)
    }

    // MARK: - Tests: Drafts

    func test_didTapSaveDraft_whenEmpty_saysSoAndClosesAfterTheAlert() async {
        let instanceUnderTest = makeInstanceUnderTest()

        await instanceUnderTest.didTapSaveDraft()

        XCTAssertFalse(testUtility.emailClient.createDraftEmailMessageCalled)
        XCTAssertTrue(instanceUnderTest.showAlert)
        instanceUnderTest.didDismissAlert()
        XCTAssertTrue(instanceUnderTest.isFinished)
    }

    func test_didTapSaveDraft_newMessage_createsADraftWithTheAlias() async {
        let instanceUnderTest = makeInstanceUnderTest()
        instanceUnderTest.to = "to@test.org"
        instanceUnderTest.selectedAliasId = "aliasId"

        await instanceUnderTest.didTapSaveDraft()

        XCTAssertTrue(testUtility.emailClient.createDraftEmailMessageCalled)
        XCTAssertEqual(testUtility.emailClient.createDraftEmailMessageParameter?.emailAliasId, "aliasId")
        XCTAssertFalse(testUtility.emailClient.updateDraftEmailMessageCalled)
        XCTAssertTrue(instanceUnderTest.isFinished)
    }

    func test_didTapSaveDraft_withoutAlias_passesNoAlias() async {
        let instanceUnderTest = makeInstanceUnderTest()
        instanceUnderTest.to = "to@test.org"

        await instanceUnderTest.didTapSaveDraft()

        XCTAssertNil(testUtility.emailClient.createDraftEmailMessageParameter?.emailAliasId)
    }

    func test_didTapSaveDraft_existingDraft_updatesIt() async {
        let instanceUnderTest = makeInstanceUnderTest(inputData: draft(id: "existingDraftId", aliasId: "aliasId"))
        instanceUnderTest.subject = "Updated Subject"

        await instanceUnderTest.didTapSaveDraft()

        XCTAssertTrue(testUtility.emailClient.updateDraftEmailMessageCalled)
        XCTAssertFalse(testUtility.emailClient.createDraftEmailMessageCalled)
        XCTAssertEqual(testUtility.emailClient.updateDraftEmailMessageParameter?.id, "existingDraftId")
        XCTAssertEqual(testUtility.emailClient.updateDraftEmailMessageParameter?.emailAliasId, "aliasId")
    }

    func test_didConfirmDeleteDraft_usesTheDraftsAliasWhenNoneChosen() async {
        let instanceUnderTest = makeInstanceUnderTest(inputData: draft(id: "draftToDelete", aliasId: "inputDataAliasId"))
        instanceUnderTest.selectedAliasId = nil

        await instanceUnderTest.didConfirmDeleteDraft()

        XCTAssertEqual(testUtility.emailClient.deleteDraftEmailMessagesParameter?.ids, ["draftToDelete"])
        XCTAssertEqual(testUtility.emailClient.deleteDraftEmailMessagesParameter?.emailAliasId, "inputDataAliasId")
        XCTAssertTrue(instanceUnderTest.isFinished)
    }

    func test_didConfirmDeleteDraft_withoutAlias_passesNoAlias() async {
        let instanceUnderTest = makeInstanceUnderTest(inputData: draft(id: "draftToDelete"))

        await instanceUnderTest.didConfirmDeleteDraft()

        XCTAssertNil(testUtility.emailClient.deleteDraftEmailMessagesParameter?.emailAliasId)
    }

    func test_didConfirmDeleteDraft_onFailure_presentsErrorThenCloses() async {
        testUtility.emailClient.deleteDraftEmailMessagesWillThrow = true
        let instanceUnderTest = makeInstanceUnderTest(inputData: draft())

        await instanceUnderTest.didConfirmDeleteDraft()

        XCTAssertTrue(instanceUnderTest.showAlert)
        XCTAssertFalse(instanceUnderTest.isFinished)
        instanceUnderTest.didDismissAlert()
        XCTAssertTrue(instanceUnderTest.isFinished)
    }

    // MARK: - Tests: Schedule

    func test_didTapSchedule_schedulesTheDraft() async {
        testUtility.emailClient.scheduleSendDraftMessageResult = ScheduledDraftMessage(
            id: "draftId",
            emailAddressId: "emailAddressId",
            emailAliasId: "aliasId",
            sendAt: Date().addingTimeInterval(3600),
            owner: "owner",
            owners: [],
            state: .scheduled,
            createdAt: Date(),
            updatedAt: Date()
        )
        let sendAt = Date().addingTimeInterval(3600)
        let instanceUnderTest = makeInstanceUnderTest(inputData: draft(aliasId: "aliasId"))

        await instanceUnderTest.didTapSchedule(sendAt: sendAt)

        XCTAssertEqual(testUtility.emailClient.scheduleSendDraftMessageParameter?.id, "draftId")
        XCTAssertEqual(testUtility.emailClient.scheduleSendDraftMessageParameter?.sendAt, sendAt)
        XCTAssertEqual(testUtility.emailClient.scheduleSendDraftMessageParameter?.emailAliasId, "aliasId")
        XCTAssertTrue(instanceUnderTest.isFinished)
    }

    func test_didTapSchedule_inThePast_presentsError() async {
        let instanceUnderTest = makeInstanceUnderTest(inputData: draft())

        await instanceUnderTest.didTapSchedule(sendAt: Date().addingTimeInterval(-60))

        XCTAssertFalse(testUtility.emailClient.scheduleSendDraftMessageCalled)
        XCTAssertTrue(instanceUnderTest.showAlert)
    }

    func test_didConfirmCancelSchedule_passesTheAlias() async {
        testUtility.emailClient.cancelScheduledDraftMessageResult = "scheduledDraftId"
        let instanceUnderTest = makeInstanceUnderTest(inputData: draft(id: "scheduledDraftId", scheduledAt: Date().addingTimeInterval(3600)))
        instanceUnderTest.selectedAliasId = "scheduleAliasId"

        await instanceUnderTest.didConfirmCancelSchedule()

        XCTAssertEqual(testUtility.emailClient.cancelScheduledDraftMessageParameter?.id, "scheduledDraftId")
        XCTAssertEqual(testUtility.emailClient.cancelScheduledDraftMessageParameter?.emailAliasId, "scheduleAliasId")
        XCTAssertTrue(instanceUnderTest.isFinished)
    }

    // MARK: - Tests: Attachments

    func test_didPickFile_attachesItWithItsMimeType() throws {
        let fileURL = try XCTUnwrap(Bundle(for: type(of: self)).url(forResource: "anonyome", withExtension: "png"))
        let instanceUnderTest = makeInstanceUnderTest()

        instanceUnderTest.didPickFile(at: fileURL)
        instanceUnderTest.didPickFile(at: fileURL)

        XCTAssertEqual(instanceUnderTest.attachments.count, 1, "The same file replaces itself")
        XCTAssertEqual(instanceUnderTest.attachments.first?.filename, "anonyome.png")
        XCTAssertEqual(instanceUnderTest.attachments.first?.mimetype, "image/png")
        XCTAssertEqual(instanceUnderTest.attachments.first?.data, try Data(contentsOf: fileURL))
        XCTAssertFalse(instanceUnderTest.isEmpty)
    }

    func test_didPickImage_namesItByType() {
        let instanceUnderTest = makeInstanceUnderTest()

        instanceUnderTest.didPickImage(data: Data([1, 2, 3]), contentType: .heic)

        XCTAssertEqual(instanceUnderTest.attachments.first?.filename, "Image 1.heic")
    }

    func test_didTapRemove_removesTheAttachment() {
        let instanceUnderTest = makeInstanceUnderTest()
        instanceUnderTest.didPickImage(data: Data([1]), contentType: .png)
        let attachment = instanceUnderTest.attachments[0]

        instanceUnderTest.didTapRemove(attachment)

        XCTAssertTrue(instanceUnderTest.attachments.isEmpty)
    }
}
