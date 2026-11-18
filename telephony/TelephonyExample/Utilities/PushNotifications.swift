//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import Foundation
import Observation
import SudoLogging
@preconcurrency import SudoNotification
@preconcurrency import SudoTelephony
@preconcurrency import SudoUser
import UIKit

/// Registers this device for telephony push notifications and keeps its notification configuration, so screens can turn
/// notifications on or off for a phone number.
///
/// The device is registered once it has both a push token from APNs and a signed in user, whichever comes last. Signing out
/// forgets the registration, so the next user to sign in registers again.
@MainActor
@Observable
final class PushNotifications {

    // MARK: - Properties

    /// The device's notification configuration, or `nil` until the device is registered.
    private(set) var configuration: NotificationConfiguration?

    /// True if this environment supports push notifications and the device is registered, so settings can be changed.
    var isAvailable: Bool {
        client != nil && configuration != nil
    }

    /// True if this environment has a notification service, so registering with APNs is worthwhile.
    var isSupported: Bool {
        client != nil
    }

    /// The notification service client, or `nil` if `sudoplatformconfig.json` has no `notificationService` section, or its
    /// `telephonyService` section isn't marked `"notifiable": true`.
    @ObservationIgnored private let client: SudoNotificationClient?

    /// The push token from APNs, once the app has registered for remote notifications.
    @ObservationIgnored private var deviceToken: Data?

    /// Tells the notification service which fields telephony notifications can be filtered on.
    @ObservationIgnored private let filterClient: SudoNotificationFilterClient

    /// True while the device is being registered, so a token and a sign in arriving together register once.
    @ObservationIgnored private var isRegistering = false

    /// True once a user has signed in, until they sign out.
    @ObservationIgnored private var isSignedIn = false

    /// The push token the signed in user's device registration was made with.
    @ObservationIgnored private var registeredToken: Data?

    // MARK: - Lifecycle

    init(userClient: SudoUserClient) {
        let filterClient = DefaultSudoTelephonyNotificationFilterClient()
        self.filterClient = filterClient
        do {
            client = try DefaultSudoNotificationClient(userClient: userClient, notifiableServices: [filterClient])
        } catch {
            Logger.sampleLogger.info("Push notifications aren't available in this environment: \(error)")
            client = nil
        }
    }

    // MARK: - Methods

    /// Notes the push token APNs gave this device, and registers the device if a user is signed in.
    func didReceive(deviceToken: Data) async {
        Logger.sampleLogger.info("Received push token \(deviceToken.map { String(format: "%02x", $0) }.joined())")
        self.deviceToken = deviceToken
        await registerIfReady()
    }

    /// Registers the device for the user who has just signed in, if APNs has already given it a push token.
    func didSignIn() async {
        isSignedIn = true
        await registerIfReady()
    }

    /// Forgets the signed out user's registration and configuration.
    func didSignOut() {
        isSignedIn = false
        registeredToken = nil
        configuration = nil
    }

    /// Whether the signed in user gets notifications for messages to a phone number.
    func areNotificationsEnabled(forPhoneNumberId phoneNumberId: String) -> Bool {
        configuration?.areTelephonyNotificationsEnabled(forPhoneNumberWithId: phoneNumberId) ?? false
    }

    /// Turns notifications on or off for messages to a phone number.
    ///
    /// - Throws: `SudoNotificationError` if the configuration couldn't be saved; the previous configuration is kept.
    func setNotifications(enabled: Bool, forPhoneNumberId phoneNumberId: String) async throws {
        guard let client, let configuration, let deviceToken else { return }
        let updated = configuration.setTelephonyNotifications(forPhoneNumberId: phoneNumberId, enabled: enabled)
        self.configuration = try await save(updated, client: client, deviceToken: deviceToken)
    }

    // MARK: - Helpers

    /// Registers the device and sets up its telephony notification rules, once there's both a push token and a signed in user
    /// and the device isn't already registered with that token.
    private func registerIfReady() async {
        guard
            let client,
            let deviceToken,
            isSignedIn,
            !isRegistering,
            registeredToken != deviceToken
        else {
            return
        }
        isRegistering = true
        defer { isRegistering = false }

        let device = Self.device(deviceToken: deviceToken)
        do {
            try await register(device, client: client)
            let existing = (try? await client.getNotificationConfiguration(device: device)) ?? NotificationConfiguration(configs: [])
            configuration = try await save(existing.initTelephonyNotifications(), client: client, deviceToken: deviceToken)
            registeredToken = deviceToken
            Logger.sampleLogger.info("Registered for telephony push notifications")
        } catch {
            Logger.sampleLogger.error("Failed to register for push notifications: \(error)")
        }
    }

    /// Updates the device's registration, or creates it if the notification service doesn't have one.
    private func register(_ device: NotificationDeviceInputProvider, client: SudoNotificationClient) async throws {
        do {
            try await client.updateNotificationRegistration(device: device)
        } catch SudoNotificationError.notFound {
            try await client.registerNotification(device: device)
        }
    }

    /// Saves a notification configuration for this device, returning it as the service stored it.
    private func save(
        _ configuration: NotificationConfiguration,
        client: SudoNotificationClient,
        deviceToken: Data
    ) async throws -> NotificationConfiguration {
        let device = Self.device(deviceToken: deviceToken)
        let input = NotificationSettingsInput(
            bundleId: device.bundleIdentifier,
            deviceId: device.deviceIdentifier,
            filter: configuration.configs,
            services: [filterClient.getSchema()]
        )
        return try await client.setNotificationConfiguration(config: input)
    }

    /// This device as the notification service identifies it.
    private static func device(deviceToken: Data) -> DefaultNotificationDeviceInputProvider {
        DefaultNotificationDeviceInputProvider(
            deviceIdentifier: UIDevice.current.identifierForVendor?.uuidString ?? "unknown",
            pushToken: deviceToken
        )
    }
}
