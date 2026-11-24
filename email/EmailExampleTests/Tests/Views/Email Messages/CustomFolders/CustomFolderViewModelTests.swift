//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import XCTest
import SudoEmail
@testable import EmailExample

@MainActor
class CustomFolderViewModelTests: XCTestCase {

    // MARK: - Properties

    var testUtility: EmailExampleTestUtility!

    let emailAddress = DataFactory.EmailSDK.generateEmailAddress(id: "emailAddressId")

    // MARK: - Lifecycle

    override func setUp() {
        testUtility = EmailExampleTestUtility()
    }

    // MARK: - Tests

    func test_create_labelsAndEnablement() {
        let instanceUnderTest = CustomFolderViewModel(mode: .create, emailAddress: emailAddress)

        XCTAssertEqual(instanceUnderTest.title, "Create Custom Folder")
        XCTAssertEqual(instanceUnderTest.saveLabel, "Create")
        XCTAssertFalse(instanceUnderTest.isSaveEnabled)
        instanceUnderTest.name = "Receipts"
        XCTAssertTrue(instanceUnderTest.isSaveEnabled)
    }

    func test_create_callsCreateWithTrimmedName() async {
        testUtility.emailClient.createCustomEmailFolderResult = DataFactory.EmailSDK.generateEmailFolder()
        let instanceUnderTest = CustomFolderViewModel(mode: .create, emailAddress: emailAddress)
        instanceUnderTest.name = "  Receipts "

        await instanceUnderTest.didTapSave()

        XCTAssertEqual(testUtility.emailClient.createCustomEmailFolderParameter?.emailAddressId, "emailAddressId")
        XCTAssertEqual(testUtility.emailClient.createCustomEmailFolderParameter?.customFolderName, "Receipts")
        XCTAssertEqual(instanceUnderTest.savedFolderName, "Receipts")
        XCTAssertFalse(testUtility.emailClient.updateCustomEmailFolderCalled)
    }

    func test_update_prePopulatesNameAndCallsUpdate() async {
        testUtility.emailClient.updateCustomEmailFolderResult = DataFactory.EmailSDK.generateEmailFolder()
        let instanceUnderTest = CustomFolderViewModel(mode: .update(folderId: "folderId"), emailAddress: emailAddress, name: "Old")
        XCTAssertEqual(instanceUnderTest.title, "Update Custom Folder")
        XCTAssertEqual(instanceUnderTest.saveLabel, "Update")
        XCTAssertEqual(instanceUnderTest.name, "Old")
        instanceUnderTest.name = "New"

        await instanceUnderTest.didTapSave()

        let parameter = testUtility.emailClient.updateCustomEmailFolderParameter
        XCTAssertEqual(parameter?.emailFolderId, "folderId")
        XCTAssertEqual(parameter?.emailAddressId, "emailAddressId")
        XCTAssertEqual(parameter?.values.customFolderName, "New")
        XCTAssertEqual(instanceUnderTest.savedFolderName, "New")
        XCTAssertFalse(testUtility.emailClient.createCustomEmailFolderCalled)
    }

    func test_save_onFailure_presentsError() async {
        let instanceUnderTest = CustomFolderViewModel(mode: .create, emailAddress: emailAddress)
        instanceUnderTest.name = "Receipts"

        await instanceUnderTest.didTapSave()

        XCTAssertNil(instanceUnderTest.savedFolderName)
        XCTAssertTrue(instanceUnderTest.showError)
        XCTAssertFalse(instanceUnderTest.isLoading)
    }
}
