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
class CreateEmailAliasViewModelTests: XCTestCase {

    // MARK: - Properties

    var testUtility: EmailExampleTestUtility!
    var instanceUnderTest: CreateEmailAliasViewModel!

    let sudo = Sudo(id: "sudoId", claims: [], metadata: [:], createdAt: Date(), updatedAt: Date(), version: 1)

    // MARK: - Lifecycle

    override func setUp() {
        testUtility = EmailExampleTestUtility()
        testUtility.emailClient.listEmailDomainsResult = [
            DataFactory.EmailSDK.generateEmailDomain(domain: "example.com"),
            DataFactory.EmailSDK.generateEmailDomain(domain: "alias.example.com", isAliasDomain: true)
        ]
        testUtility.emailClient.listEmailAddressesResult = ListOutput(items: [
            DataFactory.EmailSDK.generateEmailAddress(id: "otherSudosAddress", owners: [Owner(id: "otherSudoId", issuer: "sudoplatform.sudoservice")]),
            DataFactory.EmailSDK.generateEmailAddress(
                id: "sudosAddress",
                owners: [Owner(id: "sudoId", issuer: "sudoplatform.sudoservice")],
                address: "real@example.com"
            )
        ])
        testUtility.profilesClient.getOwnershipProofResult = "proof"
        instanceUnderTest = CreateEmailAliasViewModel(sudo: sudo)
    }

    // MARK: - Tests: Loading

    func test_didAppear_loadsAliasDomainsAndTheSudosAddresses() async {
        await instanceUnderTest.didAppear()

        XCTAssertEqual(instanceUnderTest.domains, ["alias.example.com"])
        XCTAssertEqual(instanceUnderTest.domain, "alias.example.com")
        XCTAssertEqual(instanceUnderTest.emailAddresses.map(\.id), ["sudosAddress"])
        XCTAssertEqual(instanceUnderTest.realEmailAddressId, "sudosAddress")
    }

    func test_didAppear_readsWhetherExternalAliasesAreEnabled() async {
        testUtility.emailClient.getConfigurationDataResult = DataFactory.EmailSDK.generateConfigurationData(externalEmailAliasesEnabled: true)

        await instanceUnderTest.didAppear()

        XCTAssertTrue(instanceUnderTest.externalAliasesEnabled)
    }

    func test_didAppear_withNoAliasDomains_presentsErrorAndCloses() async {
        testUtility.emailClient.listEmailDomainsResult = [DataFactory.EmailSDK.generateEmailDomain(domain: "example.com")]

        await instanceUnderTest.didAppear()

        XCTAssertTrue(instanceUnderTest.showError)
        XCTAssertTrue(instanceUnderTest.shouldClose)
    }

    // MARK: - Tests: Availability

    func test_checkAvailability_checksOnTheAliasDomain() async {
        await instanceUnderTest.didAppear()
        testUtility.emailClient.checkEmailAddressAvailabilityResult = ["shop@alias.example.com"]
        instanceUnderTest.localPart = "shop"

        await instanceUnderTest.checkAvailability()

        XCTAssertEqual(testUtility.emailClient.checkEmailAddressAvailabilityParameters?.domains, ["alias.example.com"])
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

    // MARK: - Tests: Forwarding Address

    func test_external_requiresAValidAddress() async {
        await instanceUnderTest.didAppear()
        testUtility.emailClient.checkEmailAddressAvailabilityResult = ["shop@alias.example.com"]
        instanceUnderTest.localPart = "shop"
        await instanceUnderTest.checkAvailability()
        instanceUnderTest.aliasType = .external

        instanceUnderTest.externalAddress = "not an address"
        XCTAssertNil(instanceUnderTest.realAddress)
        XCTAssertFalse(instanceUnderTest.isCreateEnabled)

        instanceUnderTest.externalAddress = " me@elsewhere.com "
        XCTAssertEqual(instanceUnderTest.realAddress, "me@elsewhere.com")
        XCTAssertTrue(instanceUnderTest.isCreateEnabled)
    }

    // MARK: - Tests: Create

    func test_didTapCreate_internal_forwardsToTheChosenAddress() async {
        await instanceUnderTest.didAppear()
        instanceUnderTest.localPart = "shop"

        await instanceUnderTest.didTapCreate()

        let parameter = testUtility.emailClient.provisionEmailAliasParameter
        XCTAssertEqual(parameter?.aliasAddress, "shop@alias.example.com")
        XCTAssertEqual(parameter?.realAddress, "real@example.com")
        XCTAssertEqual(parameter?.ownershipProofToken, "proof")
        XCTAssertNotNil(instanceUnderTest.createdAlias)
    }

    func test_didTapCreate_external_forwardsToTheExternalAddress() async {
        await instanceUnderTest.didAppear()
        instanceUnderTest.localPart = "shop"
        instanceUnderTest.aliasType = .external
        instanceUnderTest.externalAddress = "me@elsewhere.com"

        await instanceUnderTest.didTapCreate()

        XCTAssertEqual(testUtility.emailClient.provisionEmailAliasParameter?.realAddress, "me@elsewhere.com")
    }

    func test_didTapCreate_withOwnershipProofFailure_presentsError() async {
        testUtility.profilesClient.getOwnershipProofResult = nil
        await instanceUnderTest.didAppear()
        instanceUnderTest.localPart = "shop"

        await instanceUnderTest.didTapCreate()

        XCTAssertFalse(testUtility.emailClient.provisionEmailAliasCalled)
        XCTAssertTrue(instanceUnderTest.showError)
        XCTAssertFalse(instanceUnderTest.shouldClose)
    }
}
