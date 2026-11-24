//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import XCTest
@testable import SudoEmail
@testable import EmailExample

@MainActor
class EmailMessageListViewModelTests: XCTestCase {

    // MARK: - Properties

    var testUtility: EmailExampleTestUtility!
    var instanceUnderTest: EmailMessageListViewModel!

    let emailAddress = DataFactory.EmailSDK.generateEmailAddress(id: "emailAddressId", address: "me@example.com")

    // MARK: - Lifecycle

    override func setUp() {
        testUtility = EmailExampleTestUtility()
        instanceUnderTest = EmailMessageListViewModel(emailAddress: emailAddress)
    }

    // MARK: - Helpers

    func listResult(_ messages: [EmailMessage]) -> ListAPIResult<EmailMessage, PartialEmailMessage> {
        .success(ListAPIResult<EmailMessage, PartialEmailMessage>.ListSuccessResult(items: messages))
    }

    func message(id: String, createdAt: Date = Date()) -> EmailMessage {
        DataFactory.EmailSDK.generateEmailMessage(id: id, emailAddressId: "emailAddressId", createdAt: createdAt)
    }

    func blocked(_ address: String) -> UnsealedBlockedAddress {
        UnsealedBlockedAddress(hashedBlockedValue: "hash-\(address)", address: address, action: .drop, status: .completed, emailAddressId: nil)
    }

    /// Loads Inbox with the given messages.
    func loadInbox(_ messages: [EmailMessage]) async {
        testUtility.emailClient.listEmailMessagesForEmailFolderIdResult = listResult(messages)
        await instanceUnderTest.loadFolder()
    }

    // MARK: - Tests: Loading

    func test_loadFolder_inbox_listsItsMessagesNewestFirst() async {
        let older = message(id: "older", createdAt: Date(timeIntervalSince1970: 1))
        let newer = message(id: "newer", createdAt: Date(timeIntervalSince1970: 2))

        await loadInbox([older, newer])

        XCTAssertEqual(testUtility.emailClient.listEmailMessagesForEmailFolderIdParameters.last?.emailFolderId, "emailAddressId-INBOX")
        XCTAssertEqual(instanceUnderTest.messages.map(\.id), ["newer", "older"])
        XCTAssertTrue(instanceUnderTest.hasLoaded)
        XCTAssertFalse(instanceUnderTest.isLoading)
    }

    func test_loadFolder_onFailure_presentsError() async {
        testUtility.emailClient.listEmailMessagesForEmailFolderIdResult = nil

        await instanceUnderTest.loadFolder()

        XCTAssertTrue(instanceUnderTest.showAlert)
        XCTAssertTrue(instanceUnderTest.hasLoaded)
    }

    func test_select_drafts_listsDraftsOnly() async {
        await instanceUnderTest.select(.drafts)

        XCTAssertTrue(testUtility.emailClient.listDraftEmailMessageMetadataForEmailAddressIdCalled)
        XCTAssertTrue(testUtility.emailClient.getDraftEmailMessageCalled)
        XCTAssertFalse(testUtility.emailClient.listEmailMessagesForEmailFolderIdCalled)
        XCTAssertEqual(instanceUnderTest.messages.count, 1)
        XCTAssertEqual(instanceUnderTest.messages.first?.folderId, "emailAddressId-DRAFTS")
    }

    func test_select_drafts_withNoDrafts_isEmpty() async {
        testUtility.emailClient.listDraftEmailMessageMetadataForEmailAddressIdReturnsEmpty = true

        await instanceUnderTest.select(.drafts)

        XCTAssertTrue(instanceUnderTest.messages.isEmpty)
        XCTAssertFalse(testUtility.emailClient.listScheduledDraftMessagesForEmailAddressIdCalled)
    }

    func test_select_blocklist_listsTheBlockedAddresses() async {
        testUtility.emailClient.getEmailAddressBlocklistResult = [blocked("spam@example.com")]

        await instanceUnderTest.select(.blocklist)

        XCTAssertEqual(instanceUnderTest.blockedAddresses.map(\.address), ["spam@example.com"])
    }

    func test_folders_listsTheStandardOnesThenCustomThenDraftsAndBlocklist() async {
        testUtility.emailClient.listEmailFoldersForEmailAddressIdResult = ListOutput(items: [
            DataFactory.EmailSDK.generateEmailFolder(id: "trashId", folderName: "TRASH"),
            DataFactory.EmailSDK.generateEmailFolder(id: "inboxId", folderName: "INBOX"),
            DataFactory.EmailSDK.generateEmailFolder(id: "customId", folderName: "CUSTOM", customFolderName: "Receipts")
        ])
        testUtility.emailClient.listEmailMessagesForEmailFolderIdResult = listResult([])

        await instanceUnderTest.refresh()

        XCTAssertEqual(
            instanceUnderTest.folders,
            [.standard(.inbox), .standard(.trash), .custom(id: "customId", name: "Receipts"), .drafts, .blocklist]
        )
        XCTAssertEqual(testUtility.emailClient.listEmailMessagesForEmailFolderIdParameters.last?.emailFolderId, "inboxId")
    }

    // MARK: - Tests: Delete

    func test_delete_fromInbox_movesTheMessageToTrash() async {
        testUtility.emailClient.updateEmailMessagesResult = BatchOperationResult(status: .success)
        await loadInbox([message(id: "messageId")])

        await instanceUnderTest.delete(instanceUnderTest.messages[0])

        XCTAssertEqual(testUtility.emailClient.updateEmailMessagesParameter?.ids, ["messageId"])
        XCTAssertEqual(testUtility.emailClient.updateEmailMessagesParameter?.values.folderId, "emailAddressId-TRASH")
        XCTAssertTrue(instanceUnderTest.messages.isEmpty)
    }

    func test_delete_fromInbox_onFailure_putsTheMessageBack() async {
        testUtility.emailClient.updateEmailMessagesResult = BatchOperationResult(status: .failure)
        await loadInbox([message(id: "first"), message(id: "messageId", createdAt: Date(timeIntervalSince1970: 1))])

        await instanceUnderTest.delete(instanceUnderTest.messages[1])

        XCTAssertEqual(instanceUnderTest.messages.map(\.id), ["first", "messageId"])
        XCTAssertTrue(instanceUnderTest.showAlert)
    }

    func test_delete_fromInbox_onError_putsTheMessageBack() async {
        testUtility.emailClient.updateEmailMessagesWillThrow = true
        await loadInbox([message(id: "messageId")])

        await instanceUnderTest.delete(instanceUnderTest.messages[0])

        XCTAssertEqual(instanceUnderTest.messages.map(\.id), ["messageId"])
    }

    func test_delete_fromTrash_deletesForGood() async {
        testUtility.emailClient.deleteEmailMessageResult = DeleteEmailMessageSuccessResult(id: "messageId")
        testUtility.emailClient.listEmailMessagesForEmailFolderIdResult = listResult([message(id: "messageId")])
        await instanceUnderTest.select(.standard(.trash))

        await instanceUnderTest.delete(instanceUnderTest.messages[0])

        XCTAssertEqual(testUtility.emailClient.deleteEmailMessageParameter, "messageId")
        XCTAssertFalse(testUtility.emailClient.updateEmailMessagesCalled)
        XCTAssertTrue(instanceUnderTest.messages.isEmpty)
    }

    func test_delete_fromTrash_onFailure_putsTheMessageBack() async {
        testUtility.emailClient.listEmailMessagesForEmailFolderIdResult = listResult([message(id: "messageId")])
        await instanceUnderTest.select(.standard(.trash))

        await instanceUnderTest.delete(instanceUnderTest.messages[0])

        XCTAssertEqual(instanceUnderTest.messages.map(\.id), ["messageId"])
        XCTAssertTrue(instanceUnderTest.showAlert)
    }

    func test_delete_draft_deletesTheDraft() async {
        await instanceUnderTest.select(.drafts)
        let draft = instanceUnderTest.messages[0]

        await instanceUnderTest.delete(draft)

        XCTAssertEqual(testUtility.emailClient.deleteDraftEmailMessagesParameter?.ids, [draft.id])
        XCTAssertTrue(instanceUnderTest.messages.isEmpty)
    }

    func test_delete_draft_onFailure_putsItBack() async {
        testUtility.emailClient.deleteDraftEmailMessagesWillThrow = true
        await instanceUnderTest.select(.drafts)

        await instanceUnderTest.delete(instanceUnderTest.messages[0])

        XCTAssertEqual(instanceUnderTest.messages.count, 1)
    }

    // MARK: - Tests: Empty Trash

    func test_didConfirmEmptyTrash_deletesEveryMessageInTrash() async {
        testUtility.emailClient.deleteEmailMessagesResult = BatchOperationResult(status: .success)
        testUtility.emailClient.listEmailMessagesForEmailFolderIdResult = listResult([message(id: "a"), message(id: "b")])
        await instanceUnderTest.select(.standard(.trash))

        await instanceUnderTest.didConfirmEmptyTrash()

        XCTAssertEqual(Set(testUtility.emailClient.deleteEmailMessagesParameter ?? []), ["a", "b"])
        XCTAssertFalse(instanceUnderTest.showAlert)
    }

    func test_didConfirmEmptyTrash_onFailureOrPartial_presentsError() async {
        for status in [BatchOperationResultStatus.failure, .partial] {
            testUtility.emailClient.deleteEmailMessagesResult = BatchOperationResult(status: status)
            testUtility.emailClient.listEmailMessagesForEmailFolderIdResult = listResult([message(id: "a")])
            instanceUnderTest = EmailMessageListViewModel(emailAddress: emailAddress)
            await instanceUnderTest.select(.standard(.trash))

            await instanceUnderTest.didConfirmEmptyTrash()

            XCTAssertTrue(instanceUnderTest.showAlert, "\(status)")
        }
    }

    func test_didConfirmEmptyTrash_onError_presentsError() async {
        testUtility.emailClient.deleteEmailMessagesWillThrow = true
        testUtility.emailClient.listEmailMessagesForEmailFolderIdResult = listResult([message(id: "a")])
        await instanceUnderTest.select(.standard(.trash))

        await instanceUnderTest.didConfirmEmptyTrash()

        XCTAssertTrue(instanceUnderTest.showAlert)
    }

    // MARK: - Tests: Custom Folders

    func test_didConfirmDeleteCustomFolder_deletesItAndShowsInbox() async {
        testUtility.emailClient.deleteCustomEmailFolderResult = DataFactory.EmailSDK.generateEmailFolder(id: "customId")
        testUtility.emailClient.listEmailMessagesForEmailFolderIdResult = listResult([])
        await instanceUnderTest.select(.custom(id: "customId", name: "Receipts"))

        await instanceUnderTest.didConfirmDeleteCustomFolder()

        XCTAssertEqual(testUtility.emailClient.deleteCustomEmailFolderParameter?.emailFolderId, "customId")
        XCTAssertEqual(testUtility.emailClient.deleteCustomEmailFolderParameter?.emailAddressId, "emailAddressId")
        XCTAssertEqual(instanceUnderTest.folder, .standard(.inbox))
    }

    func test_didSaveCustomFolder_showsTheFolder() async {
        testUtility.emailClient.listEmailFoldersForEmailAddressIdResult = ListOutput(items: [
            DataFactory.EmailSDK.generateEmailFolder(id: "inboxId", folderName: "INBOX"),
            DataFactory.EmailSDK.generateEmailFolder(id: "customId", folderName: "CUSTOM", customFolderName: "Receipts")
        ])
        testUtility.emailClient.listEmailMessagesForEmailFolderIdResult = listResult([])

        await instanceUnderTest.didSaveCustomFolder(named: "Receipts")

        XCTAssertEqual(instanceUnderTest.folder, .custom(id: "customId", name: "Receipts"))
        XCTAssertEqual(testUtility.emailClient.listEmailMessagesForEmailFolderIdParameters.last?.emailFolderId, "customId")
    }

    // MARK: - Tests: Blocklist

    func test_didTapUnblock_unblocksTheChosenAddresses() async {
        testUtility.emailClient.getEmailAddressBlocklistResult = [blocked("a@example.com"), blocked("b@example.com")]
        await instanceUnderTest.select(.blocklist)
        instanceUnderTest.toggleSelection(of: "a@example.com")

        await instanceUnderTest.didTapUnblock()

        XCTAssertEqual(testUtility.emailClient.unblockEmailAddressesByHashedValueParameter, ["hash-a@example.com"])
        XCTAssertEqual(instanceUnderTest.blockedAddresses.map(\.address), ["b@example.com"])
        XCTAssertTrue(instanceUnderTest.selectedBlockedAddresses.isEmpty)
    }

    func test_toggleSelection_choosesAndUnchooses() {
        instanceUnderTest.toggleSelection(of: "a@example.com")
        XCTAssertEqual(instanceUnderTest.selectedBlockedAddresses, ["a@example.com"])
        instanceUnderTest.toggleSelection(of: "a@example.com")
        XCTAssertTrue(instanceUnderTest.selectedBlockedAddresses.isEmpty)
    }

    // MARK: - Tests: Subscriptions

    func test_didAppear_subscribesToCreatedDeletedAndUpdated() async {
        testUtility.emailClient.listEmailMessagesForEmailFolderIdResult = listResult([])

        await instanceUnderTest.didAppear()

        XCTAssertEqual(testUtility.emailClient.subscribeCalledTimes, 3)
        XCTAssertEqual(
            Set(testUtility.emailClient.subscribeParameters.map(\.notificationType)),
            [.messageCreated, .messageDeleted, .messageUpdated]
        )
    }

    func test_didDisappear_unsubscribes() async {
        await instanceUnderTest.didDisappear()

        XCTAssertTrue(testUtility.emailClient.unsubscribeAllCalled)
    }

    // MARK: - Tests: Scheduled Drafts

    func test_scheduledAt_onlyForScheduledDraftsInDrafts() async {
        testUtility.emailClient.listScheduledDraftMessagesForEmailAddressIdResult = ListOutput(items: [])
        await instanceUnderTest.select(.drafts)
        let draft = instanceUnderTest.messages[0]

        XCTAssertNil(instanceUnderTest.scheduledAt(for: draft))
    }
}
