//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import Foundation
import Observation
import SudoLogging
@preconcurrency import SudoTelephonyCommon

/// Turns push notifications on or off for one of the user's phone numbers.
@Observable
@MainActor
final class PhoneNumberSettingsViewModel {

    // MARK: - Properties

    /// The phone number whose settings are shown.
    let phoneNumber: PhoneNumber

    /// Whether this device gets a push notification when the number receives a message.
    private(set) var notificationsEnabled: Bool

    /// True while the notification setting is being saved.
    var isLoading = false

    /// True if `errorMessage` should be presented to the user.
    var showError = false

    /// The error to present to the user.
    var errorMessage = ""

    @ObservationIgnored private let dependencies: AppDependencies

    /// True if this environment supports push notifications and the device is registered, so the setting can be changed.
    var isNotificationsAvailable: Bool {
        dependencies.pushNotifications.isAvailable
    }

    // MARK: - Lifecycle

    init(phoneNumber: PhoneNumber, dependencies: AppDependencies = AppDelegate.dependencies) {
        self.phoneNumber = phoneNumber
        self.dependencies = dependencies
        notificationsEnabled = dependencies.pushNotifications.areNotificationsEnabled(forPhoneNumberId: phoneNumber.id)
    }

    // MARK: - Actions

    /// Saves the new setting, and puts the toggle back if saving fails.
    ///
    /// - Parameter enabled: Whether notifications should be on for the phone number.
    func didChangeNotificationsEnabled(_ enabled: Bool) async {
        Logger.sampleLogger.info("Turning notifications \(enabled ? "on" : "off") for phone number \(phoneNumber.id)...")
        notificationsEnabled = enabled
        isLoading = true
        defer { isLoading = false }
        do {
            try await dependencies.pushNotifications.setNotifications(enabled: enabled, forPhoneNumberId: phoneNumber.id)
        } catch {
            Logger.sampleLogger.error("Failed to update notifications for phone number \(phoneNumber.id): \(error)")
            notificationsEnabled = !enabled
            guard await !dependencies.session.didExpire(after: error) else { return }
            errorMessage = "Unable to update notification settings: \(error.localizedDescription)"
            showError = true
        }
    }
}
