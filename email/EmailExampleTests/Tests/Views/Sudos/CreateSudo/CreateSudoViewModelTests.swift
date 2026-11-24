//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import XCTest
@testable import SudoProfiles
@testable import EmailExample

@MainActor
class CreateSudoViewModelTests: XCTestCase {

    // MARK: - Properties

    var testUtility: EmailExampleTestUtility!
    var instanceUnderTest: CreateSudoViewModel!

    // MARK: - Lifecycle

    override func setUp() {
        testUtility = EmailExampleTestUtility()
        instanceUnderTest = CreateSudoViewModel()
    }

    // MARK: - Tests

    func test_isCreateEnabled_withBlankLabel_isFalse() {
        instanceUnderTest.label = "   "

        XCTAssertFalse(instanceUnderTest.isCreateEnabled)
    }

    func test_isCreateEnabled_withLabel_isTrue() {
        instanceUnderTest.label = "Shopping"

        XCTAssertTrue(instanceUnderTest.isCreateEnabled)
    }

    func test_didTapCreate_onSuccess_setsCreatedSudo() async {
        let sudo = Sudo(id: "sudoId", claims: [], metadata: [:], createdAt: Date(), updatedAt: Date(), version: 1)
        testUtility.profilesClient.createSudoResult = sudo
        instanceUnderTest.label = "Shopping"

        await instanceUnderTest.didTapCreate()

        XCTAssertTrue(testUtility.profilesClient.createSudoCalled)
        XCTAssertEqual(instanceUnderTest.createdSudo?.id, "sudoId")
        XCTAssertFalse(instanceUnderTest.showError)
        XCTAssertFalse(instanceUnderTest.isLoading)
    }

    func test_didTapCreate_onFailure_presentsError() async {
        instanceUnderTest.label = "Shopping"

        await instanceUnderTest.didTapCreate()

        XCTAssertTrue(testUtility.profilesClient.createSudoCalled)
        XCTAssertNil(instanceUnderTest.createdSudo)
        XCTAssertTrue(instanceUnderTest.showError)
    }

    func test_didTapCreate_withInsufficientEntitlements_explainsTheLimit() async {
        testUtility.profilesClient.createSudoError = SudoProfilesClientError.insufficientEntitlements
        instanceUnderTest.label = "Shopping"

        await instanceUnderTest.didTapCreate()

        XCTAssertTrue(instanceUnderTest.showError)
        XCTAssertTrue(instanceUnderTest.errorMessage.contains("maximum number of Sudos"))
    }
}
