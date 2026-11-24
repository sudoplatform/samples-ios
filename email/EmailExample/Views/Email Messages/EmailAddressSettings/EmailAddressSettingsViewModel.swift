//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import Foundation
import Observation
import SudoEmail
import SudoLogging
import SudoNotification

/// Turns notifications on or off for one email address.
@Observable
@MainActor
final class EmailAddressSettingsViewModel {

    // MARK: - Properties

    /// The email address whose settings are shown.
    let emailAddress: EmailAddress

    /// Whether notifications are on for the email address.
    private(set) var notificationsEnabled: Bool

    /// True while the notification configuration is being saved.
    var isLoading = false

    /// True if `errorMessage` should be presented to the user.
    var showError = false

    /// The error to present to the user.
    var errorMessage = ""

    /// The app's dependencies. Read each time rather than stored, since `AppDependencies` is a value type and the saved
    /// notification configuration must reach the app's own copy.
    private var dependencies: AppDependencies {
        get { AppDelegate.dependencies }
        set { AppDelegate.dependencies = newValue }
    }

    // MARK: - Properties: Computed

    /// True if this environment supports notifications, so the setting can be changed.
    var isNotificationsAvailable: Bool {
        dependencies.notificationClient != nil && dependencies.notificationConfiguration != nil
    }

    // MARK: - Lifecycle

    init(emailAddress: EmailAddress) {
        self.emailAddress = emailAddress
        notificationsEnabled = AppDelegate.dependencies.notificationConfiguration?
            .areNotificationsEnabled(forEmailAddressWithId: emailAddress.id) ?? false
    }

    // MARK: - Actions

    /// Saves the new setting, and puts the toggle back if saving fails.
    /// - Parameter enabled: Whether notifications should be on for the email address.
    func didChangeNotificationsEnabled(_ enabled: Bool) async {
        guard
            let notificationClient = dependencies.notificationClient,
            let configuration = dependencies.notificationConfiguration
        else {
            present(error: "Notification configuration is not available for this environment")
            return
        }
        notificationsEnabled = enabled
        isLoading = true
        defer { isLoading = false }
        let newConfiguration = configuration.setEmailNotificationsForAddressId(emailAddressId: emailAddress.id, enabled: enabled)
        let input = NotificationSettingsInput(
            bundleId: dependencies.deviceInfo.bundleId,
            deviceId: dependencies.deviceInfo.deviceId,
            filter: newConfiguration.configs,
            services: [dependencies.emailNotificationFilterClient.getSchema()]
        )
        do {
            dependencies.notificationConfiguration = try await notificationClient.setNotificationConfiguration(config: input)
        } catch {
            Logger.sampleLogger.error("Failed to update notification configuration: \(error)")
            notificationsEnabled = !enabled
            guard await !dependencies.session.didExpire(after: error) else { return }
            present(error: "Unable to update notification configuration: \(error.localizedDescription)")
        }
    }

    // MARK: - Helpers

    private func present(error message: String) {
        errorMessage = message
        showError = true
    }
}
