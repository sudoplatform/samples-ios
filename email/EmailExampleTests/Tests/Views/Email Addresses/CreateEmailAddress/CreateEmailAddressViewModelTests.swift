//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import XCTest
import SudoEmail
@testable import SudoProfiles
@testable import EmailExample

@MainActor
class CreateEmailAddressViewModelTests: XCTestCase {

    // MARK: - Properties

    var testUtility: EmailExampleTestUtility!
    var instanceUnderTest: CreateEmailAddressViewModel!

    let sudo = Sudo(id: "sudoId", claims: [], metadata: [:], createdAt: Date(), updatedAt: Date(), version: 1)

    // MARK: - Lifecycle

    override func setUp() {
        testUtility = EmailExampleTestUtility()
        testUtility.emailClient.listEmailDomainsResult = [
            DataFactory.EmailSDK.generateEmailDomain(domain: "example.com"),
            DataFactory.EmailSDK.generateEmailDomain(domain: "alias.example.com", isAliasDomain: true)
        ]
        // The mock returns an address built from the input, once the spy has a result to return.
        testUtility.emailClient.provisionEmailAddressResult = DataFactory.EmailSDK.generateEmailAddress()
        instanceUnderTest = CreateEmailAddressViewModel(sudo: sudo)
    }

    // MARK: - Tests: Loading

    func test_didAppear_loadsNonAliasDomainsAndSelectsTheFirst() async {
        await instanceUnderTest.didAppear()

        XCTAssertEqual(instanceUnderTest.domains, ["example.com"])
        XCTAssertEqual(instanceUnderTest.domain, "example.com")
        XCTAssertFalse(instanceUnderTest.showError)
    }

    func test_didAppear_withNoDomains_presentsErrorAndCloses() async {
        testUtility.emailClient.listEmailDomainsResult = []

        await instanceUnderTest.didAppear()

        XCTAssertTrue(instanceUnderTest.showError)
        XCTAssertTrue(instanceUnderTest.shouldClose)
    }

    // MARK: - Tests: Availability

    func test_checkAvailability_withShortLocalPart_doesNotCallTheClient() async {
        await instanceUnderTest.didAppear()
        instanceUnderTest.localPart = "ab"

        await instanceUnderTest.checkAvailability()

        XCTAssertFalse(testUtility.emailClient.checkEmailAddressAvailabilityCalled)
        XCTAssertEqual(instanceUnderTest.availability, .unknown)
    }

    func test_checkAvailability_available_enablesCreate() async {
        await instanceUnderTest.didAppear()
        testUtility.emailClient.checkEmailAddressAvailabilityResult = ["test@example.com"]
        instanceUnderTest.localPart = "test"

        await instanceUnderTest.checkAvailability()

        XCTAssertEqual(testUtility.emailClient.checkEmailAddressAvailabilityParameters?.localParts, ["test"])
        XCTAssertEqual(testUtility.emailClient.checkEmailAddressAvailabilityParameters?.domains, ["example.com"])
        XCTAssertEqual(instanceUnderTest.availability, .available)
        XCTAssertTrue(instanceUnderTest.isCreateEnabled)
    }

    func test_checkAvailability_unavailable_disablesCreate() async {
        await instanceUnderTest.didAppear()
        testUtility.emailClient.checkEmailAddressAvailabilityResult = []
        instanceUnderTest.localPart = "taken"

        await instanceUnderTest.checkAvailability()

        XCTAssertEqual(instanceUnderTest.availability, .unavailable)
        XCTAssertFalse(instanceUnderTest.isCreateEnabled)
    }

    func test_changingLocalPart_resetsAvailability() async {
        await instanceUnderTest.didAppear()
        testUtility.emailClient.checkEmailAddressAvailabilityResult = ["test@example.com"]
        instanceUnderTest.localPart = "test"
        await instanceUnderTest.checkAvailability()

        instanceUnderTest.localPart = "test2"

        XCTAssertEqual(instanceUnderTest.availability, .unknown)
        XCTAssertFalse(instanceUnderTest.isCreateEnabled)
    }

    // MARK: - Tests: Create

    func test_didTapCreate_provisionsWithOwnershipProofAndDisplayName() async {
        await instanceUnderTest.didAppear()
        testUtility.profilesClient.getOwnershipProofResult = "proof"
        instanceUnderTest.localPart = " test "
        instanceUnderTest.displayName = "Tester"

        await instanceUnderTest.didTapCreate()

        let parameters = testUtility.emailClient.provisionEmailAddressParameters
        XCTAssertEqual(parameters?.emailAddress, "test@example.com")
        XCTAssertEqual(parameters?.ownershipProofToken, "proof")
        XCTAssertEqual(parameters?.alias, "Tester")
        XCTAssertEqual(instanceUnderTest.createdEmailAddress?.emailAddress, "test@example.com")
    }

    func test_didTapCreate_withBlankDisplayName_sendsNone() async {
        await instanceUnderTest.didAppear()
        testUtility.profilesClient.getOwnershipProofResult = "proof"
        instanceUnderTest.localPart = "test"
        instanceUnderTest.displayName = "  "

        await instanceUnderTest.didTapCreate()

        XCTAssertNil(testUtility.emailClient.provisionEmailAddressParameters?.alias)
    }

    func test_didTapCreate_onFailure_presentsErrorWithoutClosing() async {
        await instanceUnderTest.didAppear()
        testUtility.profilesClient.getOwnershipProofResult = "proof"
        instanceUnderTest.localPart = "failing"

        await instanceUnderTest.didTapCreate()

        XCTAssertNil(instanceUnderTest.createdEmailAddress)
        XCTAssertTrue(instanceUnderTest.showError)
        XCTAssertFalse(instanceUnderTest.shouldClose)
    }
}
