//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import UIKit
import XCTest
@testable import SudoEmail
@testable import SudoProfiles
@testable import EmailExample

@MainActor
class SudoDetailViewModelTests: XCTestCase {

    // MARK: - Properties

    var testUtility: EmailExampleTestUtility!
    var instanceUnderTest: SudoDetailViewModel!

    let sudo = Sudo(id: "sudoId", claims: [], metadata: [:], createdAt: Date(), updatedAt: Date(), version: 1)

    let owners = [Owner(id: "sudoId", issuer: "sudoplatform.sudoservice")]

    // MARK: - Lifecycle

    override func setUp() {
        testUtility = EmailExampleTestUtility()
        instanceUnderTest = SudoDetailViewModel(sudo: sudo)
    }

    // MARK: - Helpers

    func alias(id: String, type: EmailAlias.RealAddressType = .internal, status: EmailAlias.EmailAliasStatus = .enabled) -> EmailAlias {
        DataFactory.EmailSDK.generateEmailAlias(id: id, owners: owners, realAddressType: type, status: status)
    }

    // MARK: - Tests: Copy

    func test_didTapCopy_copiesTheAddressAndConfirms() {
        instanceUnderTest.didTapCopy("someone@example.com")

        XCTAssertEqual(UIPasteboard.general.string, "someone@example.com")
        XCTAssertEqual(instanceUnderTest.toastMessage, "someone@example.com copied")
    }

    // MARK: - Tests: Loading

    func test_startsLoading() {
        XCTAssertTrue(instanceUnderTest.isLoadingEmailAddresses)
        XCTAssertTrue(instanceUnderTest.isLoadingEmailAliases)
    }

    func test_didAppear_listsTheSudosAddressesAndAliasesOnly() async {
        testUtility.emailClient.listEmailAddressesResult = ListOutput(items: [
            DataFactory.EmailSDK.generateEmailAddress(id: "mine", owners: owners),
            DataFactory.EmailSDK.generateEmailAddress(id: "other", owners: [Owner(id: "otherSudo", issuer: "sudoplatform.sudoservice")])
        ])
        testUtility.emailClient.listEmailAliasesForOwnerResult = ListOutput(items: [
            alias(id: "myAlias"),
            DataFactory.EmailSDK.generateEmailAlias(id: "otherAlias", owners: [Owner(id: "otherSudo", issuer: "sudoplatform.sudoservice")])
        ])

        await instanceUnderTest.didAppear()

        XCTAssertEqual(instanceUnderTest.emailAddresses.map(\.id), ["mine"])
        XCTAssertEqual(instanceUnderTest.emailAliases.map(\.id), ["myAlias"])
        XCTAssertFalse(instanceUnderTest.isLoadingEmailAddresses)
        XCTAssertFalse(instanceUnderTest.isLoadingEmailAliases)
    }

    func test_didAppear_withAliasesDisabled_listsNone() async {
        testUtility.emailClient.getConfigurationDataResult = DataFactory.EmailSDK.generateConfigurationData(emailAliasesEnabled: false)

        await instanceUnderTest.didAppear()

        XCTAssertFalse(instanceUnderTest.aliasesEnabled)
        XCTAssertTrue(instanceUnderTest.emailAliases.isEmpty)
        XCTAssertFalse(testUtility.emailClient.listEmailAliasesForOwnerCalled)
    }

    // MARK: - Tests: Email Addresses

    func test_deleteEmailAddress_asksThenDeletes() async {
        let emailAddress = DataFactory.EmailSDK.generateEmailAddress(id: "addressId", owners: owners)
        testUtility.emailClient.listEmailAddressesResult = ListOutput(items: [emailAddress])
        testUtility.emailClient.deprovisionEmailAddressResult = emailAddress
        await instanceUnderTest.didAppear()

        instanceUnderTest.didSwipeToDelete(emailAddress)
        XCTAssertEqual(instanceUnderTest.emailAddressPendingDeletion?.id, "addressId")
        await instanceUnderTest.didConfirmDeleteEmailAddress()

        XCTAssertEqual(testUtility.emailClient.deprovisionEmailAddressParameter, "addressId")
        XCTAssertTrue(instanceUnderTest.emailAddresses.isEmpty)
        XCTAssertNil(instanceUnderTest.emailAddressPendingDeletion)
    }

    func test_deleteEmailAddress_onFailure_keepsIt() async {
        let emailAddress = DataFactory.EmailSDK.generateEmailAddress(id: "failId", owners: owners)
        testUtility.emailClient.listEmailAddressesResult = ListOutput(items: [emailAddress])
        testUtility.emailClient.deprovisionEmailAddressResult = emailAddress
        await instanceUnderTest.didAppear()

        instanceUnderTest.didSwipeToDelete(emailAddress)
        await instanceUnderTest.didConfirmDeleteEmailAddress()

        XCTAssertEqual(instanceUnderTest.emailAddresses.count, 1)
        XCTAssertTrue(instanceUnderTest.showAlert)
    }

    // MARK: - Tests: Alias Actions

    func test_actions_internalAlias() {
        XCTAssertEqual(instanceUnderTest.actions(for: alias(id: "a", status: .enabled)), [.delete, .disable])
        XCTAssertEqual(instanceUnderTest.actions(for: alias(id: "a", status: .disabled)), [.delete, .enable])
    }

    func test_actions_externalAlias_followTheResolver() {
        XCTAssertEqual(instanceUnderTest.actions(for: alias(id: "a", type: .external, status: .pending)), [.verify, .delete])
        XCTAssertEqual(instanceUnderTest.actions(for: alias(id: "a", type: .external, status: .locked)), [.delete])
    }

    func test_needsVerification_onlyPendingExternalAliases() {
        XCTAssertTrue(instanceUnderTest.needsVerification(alias(id: "a", type: .external, status: .pending)))
        XCTAssertFalse(instanceUnderTest.needsVerification(alias(id: "a", type: .external, status: .enabled)))
        XCTAssertFalse(instanceUnderTest.needsVerification(alias(id: "a", type: .internal, status: .pending)))
    }

    func test_disable_replacesTheAlias() async {
        testUtility.emailClient.listEmailAliasesForOwnerResult = ListOutput(items: [alias(id: "aliasId")])
        await instanceUnderTest.didAppear()

        await instanceUnderTest.perform(.disable, on: instanceUnderTest.emailAliases[0])

        XCTAssertEqual(testUtility.emailClient.disableEmailAliasParameter?.emailAliasId, "aliasId")
        XCTAssertEqual(instanceUnderTest.emailAliases.first?.status, .disabled)
    }

    func test_enable_replacesTheAlias() async {
        testUtility.emailClient.listEmailAliasesForOwnerResult = ListOutput(items: [alias(id: "aliasId", status: .disabled)])
        await instanceUnderTest.didAppear()

        await instanceUnderTest.perform(.enable, on: instanceUnderTest.emailAliases[0])

        XCTAssertEqual(instanceUnderTest.emailAliases.first?.status, .enabled)
    }

    func test_delete_removesTheAlias() async {
        testUtility.emailClient.listEmailAliasesForOwnerResult = ListOutput(items: [alias(id: "aliasId")])
        await instanceUnderTest.didAppear()

        await instanceUnderTest.perform(.delete, on: instanceUnderTest.emailAliases[0])

        XCTAssertEqual(testUtility.emailClient.deprovisionEmailAliasParameter?.emailAliasId, "aliasId")
        XCTAssertTrue(instanceUnderTest.emailAliases.isEmpty)
    }

    // MARK: - Tests: Verification

    func test_verification_sendsACodeThenVerifiesIt() async {
        let pending = alias(id: "aliasId", type: .external, status: .pending)

        await instanceUnderTest.perform(.verify, on: pending)
        XCTAssertEqual(instanceUnderTest.aliasPendingVerification?.id, "aliasId")
        XCTAssertNil(testUtility.emailClient.verifyExternalEmailAddressParameter?.verificationCode)

        instanceUnderTest.verificationCode = "123456"
        XCTAssertTrue(instanceUnderTest.isVerificationCodeValid)
        await instanceUnderTest.didSubmitVerificationCode()

        XCTAssertEqual(testUtility.emailClient.verifyExternalEmailAddressParameter?.verificationCode, "123456")
        XCTAssertEqual(instanceUnderTest.alertTitle, "Verified")
        XCTAssertNil(instanceUnderTest.aliasPendingVerification)
    }

    func test_verification_rejectedCode_saysWhy() async {
        testUtility.emailClient.verifyExternalEmailAddressResult = VerifyExternalEmailAddressResult(isVerified: false, reason: "Code expired")
        await instanceUnderTest.startVerification(of: alias(id: "aliasId", type: .external, status: .pending))
        instanceUnderTest.verificationCode = "123456"

        await instanceUnderTest.didSubmitVerificationCode()

        XCTAssertEqual(instanceUnderTest.alertTitle, "Verification Failed")
        XCTAssertEqual(instanceUnderTest.alertMessage, "Code expired")
    }

    // MARK: - Tests: Sudo

    func test_didConfirmDelete_deletesTheSudo() async {
        testUtility.profilesClient.deleteSudoFailure = false

        await instanceUnderTest.didConfirmDelete()

        XCTAssertTrue(instanceUnderTest.isDeleted)
    }

    func test_didConfirmDelete_onFailure_presentsError() async {
        await instanceUnderTest.didConfirmDelete()

        XCTAssertFalse(instanceUnderTest.isDeleted)
        XCTAssertTrue(instanceUnderTest.showAlert)
    }
}
