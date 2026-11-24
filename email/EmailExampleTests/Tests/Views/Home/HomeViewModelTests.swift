//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import XCTest
@testable import SudoKeyManager
@testable import SudoProfiles
@testable import EmailExample

@MainActor
class HomeViewModelTests: XCTestCase {

    // MARK: - Properties

    var testUtility: EmailExampleTestUtility!
    var instanceUnderTest: HomeViewModel!

    // MARK: - Lifecycle

    override func setUp() {
        testUtility = EmailExampleTestUtility()
        instanceUnderTest = HomeViewModel()
    }

    // MARK: - Helpers

    func sudo(id: String, label: String) -> Sudo {
        Sudo(
            id: id,
            claims: [Claim(name: Sudo.ClaimName.label, value: .string(value: label), sudoId: id, version: 1, algorithm: .aesCBCPKCS7Padding, keyId: "keyId")],
            metadata: [:],
            createdAt: Date(),
            updatedAt: Date(),
            version: 1
        )
    }

    // MARK: - Tests: Loading

    func test_didAppear_loadsTheSudosOnce() async {
        testUtility.profilesClient.listSudosResult = [sudo(id: "a", label: "Shopping")]

        await instanceUnderTest.didAppear()
        testUtility.profilesClient.listSudosResult = []
        await instanceUnderTest.didAppear()

        XCTAssertEqual(instanceUnderTest.sudos.map(\.id), ["a"])
        XCTAssertFalse(instanceUnderTest.isLoadingSudos)
    }

    func test_didAppear_withoutKeys_saysKeysNeedImporting() async {
        testUtility.profilesClient.listSudosError = SudoKeyManagerError.keyNotFound

        await instanceUnderTest.didAppear()

        XCTAssertTrue(instanceUnderTest.sudosNeedKeyImport)
        XCTAssertTrue(instanceUnderTest.sudos.isEmpty)
        XCTAssertFalse(instanceUnderTest.showError)
    }

    func test_didAppear_onFailure_presentsErrorAndRetriesNextTime() async {
        await instanceUnderTest.didAppear()
        XCTAssertTrue(instanceUnderTest.showError)

        testUtility.profilesClient.listSudosResult = [sudo(id: "a", label: "Shopping")]
        await instanceUnderTest.didAppear()

        XCTAssertEqual(instanceUnderTest.sudos.count, 1)
    }

    func test_didPullToRefresh_loadsAgain() async {
        testUtility.profilesClient.listSudosResult = [sudo(id: "a", label: "Shopping")]
        await instanceUnderTest.didAppear()
        testUtility.profilesClient.listSudosResult = []

        await instanceUnderTest.didPullToRefresh()

        XCTAssertTrue(instanceUnderTest.sudos.isEmpty)
        XCTAssertFalse(instanceUnderTest.isRefreshingSudos)
    }

    // MARK: - Tests: Changes From Other Screens

    func test_didCreateSudo_addsItInLabelOrder() async {
        testUtility.profilesClient.listSudosResult = [sudo(id: "b", label: "Work")]
        await instanceUnderTest.didAppear()

        instanceUnderTest.didCreateSudo(sudo(id: "a", label: "Shopping"))

        XCTAssertEqual(instanceUnderTest.sudos.map(\.id), ["a", "b"])
    }

    func test_didUpdateSudo_replacesIt() async {
        testUtility.profilesClient.listSudosResult = [sudo(id: "a", label: "Shopping")]
        await instanceUnderTest.didAppear()

        instanceUnderTest.didUpdateSudo(sudo(id: "a", label: "Groceries"))

        XCTAssertEqual(instanceUnderTest.sudo(withId: "a")?.label, "Groceries")
    }

    func test_didDeleteSudo_removesIt() async {
        testUtility.profilesClient.listSudosResult = [sudo(id: "a", label: "Shopping")]
        await instanceUnderTest.didAppear()

        instanceUnderTest.didDeleteSudo(instanceUnderTest.sudos[0])

        XCTAssertTrue(instanceUnderTest.sudos.isEmpty)
    }

    // MARK: - Tests: Delete

    func test_swipeToDelete_asksForConfirmationThenDeletes() async {
        testUtility.profilesClient.listSudosResult = [sudo(id: "a", label: "Shopping")]
        testUtility.profilesClient.deleteSudoFailure = false
        await instanceUnderTest.didAppear()

        instanceUnderTest.didSwipeToDeleteSudos(at: IndexSet(integer: 0))
        XCTAssertTrue(instanceUnderTest.showDeleteSudoConfirmation)
        await instanceUnderTest.didConfirmDeleteSudo()

        XCTAssertTrue(instanceUnderTest.sudos.isEmpty)
    }

    func test_deleteSudo_onFailure_keepsItAndPresentsError() async {
        testUtility.profilesClient.listSudosResult = [sudo(id: "a", label: "Shopping")]
        await instanceUnderTest.didAppear()

        instanceUnderTest.didSwipeToDeleteSudos(at: IndexSet(integer: 0))
        await instanceUnderTest.didConfirmDeleteSudo()

        XCTAssertEqual(instanceUnderTest.sudos.count, 1)
        XCTAssertTrue(instanceUnderTest.showError)
    }

    // MARK: - Tests: Account

    func test_deregister_asksForConfirmation() {
        instanceUnderTest.didTapDeregister()

        XCTAssertTrue(instanceUnderTest.showDeregisterConfirmation)
    }

    func test_deregister_onFailure_staysSignedInAndPresentsError() async {
        testUtility.authenticator.deregisterFail = true

        await instanceUnderTest.didConfirmDeregister()

        XCTAssertTrue(testUtility.authenticator.deregisterCalled)
        XCTAssertFalse(instanceUnderTest.isSignedOut)
        XCTAssertTrue(instanceUnderTest.showError)
        XCTAssertFalse(instanceUnderTest.isLoading)
    }

    func test_keyImportExportWithTestKeys_explainsWhyItsUnavailable() {
        instanceUnderTest.didTapKeyImportExportWithTestKeys()

        XCTAssertTrue(instanceUnderTest.showTestKeyBackupInfo)
    }
}
