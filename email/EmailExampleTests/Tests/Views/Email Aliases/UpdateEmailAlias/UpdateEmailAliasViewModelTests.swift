//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import XCTest
import SudoEmail
@testable import EmailExample

@MainActor
class UpdateEmailAliasViewModelTests: XCTestCase {

    // MARK: - Properties

    var testUtility: EmailExampleTestUtility!

    let expiresAt = Date().addingTimeInterval(86400 * 7)

    // MARK: - Lifecycle

    override func setUp() {
        testUtility = EmailExampleTestUtility()
        testUtility.emailClient.updateEmailAliasResult = DataFactory.EmailSDK.generateEmailAlias()
    }

    // MARK: - Helpers

    func makeInstanceUnderTest(expiresAt: Date? = nil, metadata: [String: String]? = nil) -> UpdateEmailAliasViewModel {
        UpdateEmailAliasViewModel(
            emailAlias: DataFactory.EmailSDK.generateEmailAlias(id: "aliasId", expiresAt: expiresAt, metadata: metadata)
        )
    }

    // MARK: - Tests: Initial State

    func test_init_prePopulatesMetadataSortedByKey() {
        let instanceUnderTest = makeInstanceUnderTest(metadata: ["key2": "value2", "key1": "value1"])

        XCTAssertEqual(instanceUnderTest.metadataText, "key1: value1, key2: value2")
    }

    func test_init_withNoMetadata_metadataTextIsEmpty() {
        XCTAssertEqual(makeInstanceUnderTest(metadata: nil).metadataText, "")
        XCTAssertEqual(makeInstanceUnderTest(metadata: [:]).metadataText, "")
    }

    func test_init_withExpiry_expiresIsOn() {
        let instanceUnderTest = makeInstanceUnderTest(expiresAt: expiresAt)

        XCTAssertTrue(instanceUnderTest.expires)
        XCTAssertEqual(instanceUnderTest.expiresAt, expiresAt)
    }

    func test_init_withNoExpiry_expiresIsOff() {
        XCTAssertFalse(makeInstanceUnderTest().expires)
    }

    func test_init_hasNoChanges() {
        let instanceUnderTest = makeInstanceUnderTest(expiresAt: expiresAt, metadata: ["key1": "value1"])

        XCTAssertNil(instanceUnderTest.changedMetadata)
        XCTAssertNil(instanceUnderTest.changedExpiresAt)
        XCTAssertFalse(instanceUnderTest.isSaveEnabled)
    }

    // MARK: - Tests: Changes

    func test_changedMetadata_parsesPairs() {
        let instanceUnderTest = makeInstanceUnderTest()
        instanceUnderTest.metadataText = "key1: val1, key2: val2"

        XCTAssertEqual(instanceUnderTest.changedMetadata, ["key1": "val1", "key2": "val2"])
        XCTAssertTrue(instanceUnderTest.isSaveEnabled)
    }

    func test_changedMetadata_keepsColonsInValues() {
        let instanceUnderTest = makeInstanceUnderTest()
        instanceUnderTest.metadataText = "url: https://example.com"

        XCTAssertEqual(instanceUnderTest.changedMetadata, ["url": "https://example.com"])
    }

    func test_changedMetadata_whenCleared_isEmptyMap() {
        let instanceUnderTest = makeInstanceUnderTest(metadata: ["key1": "value1"])
        instanceUnderTest.metadataText = ""

        XCTAssertEqual(instanceUnderTest.changedMetadata, [:])
    }

    func test_expires_turnedOnWithoutPreviousExpiry_defaultsToTomorrow() {
        let instanceUnderTest = makeInstanceUnderTest()
        instanceUnderTest.expires = true

        let changedExpiresAt = instanceUnderTest.changedExpiresAt
        XCTAssertNotNil(changedExpiresAt)
        XCTAssertEqual(changedExpiresAt?.timeIntervalSinceNow ?? 0, 86400, accuracy: 60)
    }

    func test_expires_turnedOff_sendsEpochToClearIt() {
        let instanceUnderTest = makeInstanceUnderTest(expiresAt: expiresAt)
        instanceUnderTest.expires = false

        XCTAssertEqual(instanceUnderTest.changedExpiresAt, Date(timeIntervalSince1970: 0))
    }

    // MARK: - Tests: Save

    func test_didTapSave_withNoChanges_presentsErrorWithoutCallingTheClient() async {
        let instanceUnderTest = makeInstanceUnderTest(metadata: ["key1": "value1"])

        await instanceUnderTest.didTapSave()

        XCTAssertFalse(testUtility.emailClient.updateEmailAliasCalled)
        XCTAssertTrue(instanceUnderTest.showError)
        XCTAssertEqual(instanceUnderTest.errorMessage, "No changes detected")
    }

    func test_didTapSave_sendsOnlyChangedValues() async {
        let instanceUnderTest = makeInstanceUnderTest(expiresAt: expiresAt)
        instanceUnderTest.metadataText = "name: test"

        await instanceUnderTest.didTapSave()

        let parameter = testUtility.emailClient.updateEmailAliasParameter
        XCTAssertEqual(parameter?.emailAliasId, "aliasId")
        XCTAssertEqual(parameter?.metadata, ["name": "test"])
        XCTAssertNil(parameter?.expiresAt)
        XCTAssertNotNil(instanceUnderTest.updatedAlias)
    }

    func test_didTapSave_onFailure_presentsError() async {
        testUtility.emailClient.updateEmailAliasResult = nil
        testUtility.emailClient.updateEmailAliasShouldFail = true
        let instanceUnderTest = makeInstanceUnderTest()
        instanceUnderTest.metadataText = "name: test"

        await instanceUnderTest.didTapSave()

        XCTAssertNil(instanceUnderTest.updatedAlias)
        XCTAssertTrue(instanceUnderTest.showError)
    }
}
