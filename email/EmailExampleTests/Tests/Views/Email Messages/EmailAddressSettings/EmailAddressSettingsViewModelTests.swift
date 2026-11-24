//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import XCTest
import SudoEmail
import SudoNotification
@testable import EmailExample

@MainActor
class EmailAddressSettingsViewModelTests: XCTestCase {

    // MARK: - Properties

    var testUtility: EmailExampleTestUtility!

    let emailAddress = DataFactory.EmailSDK.generateEmailAddress(id: "emailAddressId")

    // MARK: - Lifecycle

    override func setUp() {
        testUtility = EmailExampleTestUtility()
    }

    // MARK: - Tests

    func test_withoutNotificationConfiguration_isUnavailableAndOff() {
        AppDelegate.dependencies.notificationConfiguration = nil

        let instanceUnderTest = EmailAddressSettingsViewModel(emailAddress: emailAddress)

        XCTAssertFalse(instanceUnderTest.isNotificationsAvailable)
        XCTAssertFalse(instanceUnderTest.notificationsEnabled)
    }

    func test_withNotificationConfiguration_reflectsIt() {
        AppDelegate.dependencies.notificationConfiguration = NotificationConfiguration(configs: [])

        let instanceUnderTest = EmailAddressSettingsViewModel(emailAddress: emailAddress)

        XCTAssertTrue(instanceUnderTest.isNotificationsAvailable)
        XCTAssertTrue(instanceUnderTest.notificationsEnabled)
    }

    func test_didChangeNotificationsEnabled_onSuccess_savesTheConfiguration() async {
        AppDelegate.dependencies.notificationConfiguration = NotificationConfiguration(configs: [])
        let saved = NotificationConfiguration(configs: []).setEmailNotificationsForAddressId(emailAddressId: "emailAddressId", enabled: false)
        testUtility.notificationClient.setNotificationConfigurationResult = saved
        let instanceUnderTest = EmailAddressSettingsViewModel(emailAddress: emailAddress)

        await instanceUnderTest.didChangeNotificationsEnabled(false)

        XCTAssertFalse(instanceUnderTest.notificationsEnabled)
        XCTAssertFalse(instanceUnderTest.showError)
        XCTAssertEqual(
            AppDelegate.dependencies.notificationConfiguration?.areNotificationsEnabled(forEmailAddressWithId: "emailAddressId"),
            false
        )
    }

    func test_didChangeNotificationsEnabled_onFailure_restoresTheToggle() async {
        AppDelegate.dependencies.notificationConfiguration = NotificationConfiguration(configs: [])
        let instanceUnderTest = EmailAddressSettingsViewModel(emailAddress: emailAddress)

        await instanceUnderTest.didChangeNotificationsEnabled(false)

        XCTAssertTrue(instanceUnderTest.notificationsEnabled)
        XCTAssertTrue(instanceUnderTest.showError)
    }
}
