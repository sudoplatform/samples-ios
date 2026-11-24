//
// Copyright © 2024 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import Foundation
import Observation
import UIKit
import SudoEmail
import SudoKeyManager
import SudoLogging
import SudoProfiles
import SudoUser
import SudoEntitlements
import SudoNotification

struct DeviceDataHolder {
    var pushTokenRegistered: Bool = false
    var pushToken: Data?
    let deviceId: String
    let bundleId: String

    init(deviceId: String, bundleId: String) {
        self.deviceId = deviceId
        self.bundleId = bundleId
    }
}

struct AppDependencies {

    // MARK: - Properties

    let userClient: SudoUserClient
    let profilesClient: SudoProfilesClient
    let entitlementsClient: SudoEntitlementsClient
    let emailNotificationFilterClient: SudoNotificationFilterClient
    let notificationClient: SudoNotificationClient?
    let authenticator: Authenticator

    /// The email client for the signed in user.
    ///
    /// It's created once the user is signed in, by `startEmail(clientConfig:)`, rather than at launch, so it picks up
    /// how email addresses are keyed as chosen on the sign in screen. Only screens shown after signing in use it.
    @MainActor var emailClient: SudoEmailClient {
        guard let client = email.client else {
            fatalError("The email client is created when the user signs in, so it can't be used before then.")
        }
        return client
    }

    /// True if this device created a new shared email key since the user last exported a key backup, so a backup made before
    /// then doesn't contain it.
    @MainActor var emailKeyNeedsBackup: Bool {
        email.keyNeedsBackup
    }

    /// Backs up and restores the user's keys, including the email client's once the user is signed in.
    @MainActor var keyBackupService: KeyBackupService {
        DefaultKeyBackupService(userClient: userClient, profilesClient: profilesClient, emailClient: email.client)
    }

    /// Notices when the user's session has expired, so the app can send them back to sign in.
    let session: SessionMonitor

    var deviceInfo: DeviceDataHolder
    var notificationConfiguration: NotificationConfiguration?

    /// Holds the email client for the signed in session. A reference, so every copy of these dependencies sees the client created
    /// at sign in.
    private let email: EmailSession

    // MARK: - Lifecycle

    /// - Parameter emailClient: An email client to use instead of creating one at sign in, e.g. a mock in unit tests.
    @MainActor
    init(
        userClient: SudoUserClient,
        profilesClient: SudoProfilesClient,
        emailClient: SudoEmailClient? = nil,
        entitlementsClient: SudoEntitlementsClient,
        emailNotificationFilterClient: SudoNotificationFilterClient,
        notificationClient: SudoNotificationClient?,
        authenticator: Authenticator
    ) {
        self.userClient = userClient
        self.profilesClient = profilesClient
        self.entitlementsClient = entitlementsClient
        self.emailNotificationFilterClient = emailNotificationFilterClient
        self.notificationClient = notificationClient
        self.authenticator = authenticator
        email = EmailSession()
        email.client = emailClient
        session = SessionMonitor(userClient: userClient)

        guard let deviceId = UIDevice.current.identifierForVendor?.uuidString else {
            fatalError("Cannot get device ID")
        }

        guard let bundleId = Bundle.main.bundleIdentifier else {
            fatalError("Cannot get bundle ID")
        }

        self.deviceInfo = DeviceDataHolder(deviceId: deviceId, bundleId: bundleId)
    }

    @MainActor
    init() throws {
        let keyManager = LegacySudoKeyManager(serviceName: "com.sudoplatform.appservicename", keyTag: "com.sudoplatform", namespace: KeyNamespaces.registration)

        let newUserClient = try DefaultSudoUserClient(keyNamespace: "ids")

        let emailNotificationFilterClient = DefaultSudoEmailNotificationFilterClient()

        let notificationClient: SudoNotificationClient? = try? DefaultSudoNotificationClient(
            userClient: newUserClient,
            notifiableServices: [emailNotificationFilterClient]
        )

        self.init(
            userClient: newUserClient,
            profilesClient: try DefaultSudoProfilesClient(sudoUserClient: newUserClient),
            entitlementsClient: try DefaultSudoEntitlementsClient(userClient: newUserClient),
            emailNotificationFilterClient: emailNotificationFilterClient,
            notificationClient: notificationClient,
            authenticator: DefaultAuthenticator(userClient: newUserClient, keyManager: keyManager)
        )
    }

    // MARK: - Supplementary

    private enum Constants {
        /// `UserDefaults` key for the user name of the last user to sign in, used to notice when a different user signs in.
        static let lastSignedInUserKey = "com.sudoplatform.last-signed-in-user"
    }

    // MARK: - Methods

    /// Creates the email client for the user who has just signed in.
    ///
    /// - Parameter clientConfig: How the email client manages key pairs, as chosen on the sign in screen.
    @MainActor
    func startEmail(clientConfig: SudoEmailClientConfig) throws {
        email.enforcesSingletonKeyPair = clientConfig.enforceSingletonKeyPair
        email.client = try DefaultSudoEmailClient(
            keyNamespace: KeyNamespaces.email,
            userClient: userClient,
            clientConfig: clientConfig
        )
    }

    /// Creates the shared email key if the email client uses one and this device doesn't have it. Provisioning never creates
    /// it, so this must run before the user gets an email address or alias.
    ///
    /// Call once the user is signed in and prepared for, since preparing for a different user removes the previous user's keys,
    /// and again after importing keys, in case the backup didn't contain one.
    @MainActor
    func prepareEmailKeys() async throws {
        guard let client = email.client, email.enforcesSingletonKeyPair else { return }
        let result = try await client.createSingletonKeysIfAbsent()
        email.keyNeedsBackup = result.keyPair.created
        if result.keyPair.created {
            Logger.sampleLogger.info("Created the shared email key \(result.keyPair.keyId)")
        }
    }

    /// Notes that the user has exported a key backup, which now contains the shared email key.
    @MainActor
    func didExportKeys() {
        email.keyNeedsBackup = false
    }

    /// Clears all local client state and keys, e.g. after deregistering or when the user signs out and removes their data.
    func reset() async throws {
        try await resetUserData()
        try await authenticator.reset()
        UserDefaults.standard.removeObject(forKey: Constants.lastSignedInUserKey)
        await stopEmail()
    }

    /// Clears the local sign in only, keeping the user's keys so they can read their Sudos and email when they sign back in. The
    /// sign in state still has to go, otherwise a different sign in method, e.g. a TEST registration, finds the federated user
    /// registered.
    func resetSignIn() async throws {
        try await authenticator.reset()
        await stopEmail()
    }

    /// Gets the clients ready for the user who has just signed in, before anything else uses them.
    ///
    /// A plain sign out keeps the user's keys so they can read their Sudos and email when they sign back in. If a different user
    /// signs in instead, the previous user's keys and data are removed first, so the new user neither sees them nor encrypts with
    /// them.
    func prepareForSignedInUser() async throws {
        let userName = try await userClient.getUserName()
        let lastUserName = UserDefaults.standard.string(forKey: Constants.lastSignedInUserKey)
        if let lastUserName, lastUserName != userName {
            try await resetUserData()
        }
        UserDefaults.standard.set(userName, forKey: Constants.lastSignedInUserKey)
        try ensureSudoEncryptionKey()
    }

    // MARK: - Helpers

    /// Clears the signed in user's keys and cached data, leaving the sign in itself alone.
    private func resetUserData() async throws {
        try await profilesClient.reset()
        try entitlementsClient.reset()
        try await email.client?.reset()
    }

    /// Drops the signed out user's email client, so the next sign in creates one with the key mode chosen then.
    @MainActor
    private func stopEmail() {
        email.client = nil
        email.enforcesSingletonKeyPair = false
        email.keyNeedsBackup = false
    }

    /// Makes sure SudoProfiles has a key to encrypt new Sudo claims with. Its client only generates one when it's created at
    /// launch, so signing in again after its keys were removed would otherwise leave it without one until the app is relaunched.
    private func ensureSudoEncryptionKey() throws {
        if try profilesClient.getSymmetricKeyId() == nil {
            try profilesClient.generateEncryptionKey()
        }
    }
}

/// The email client for the signed in session, shared by every copy of `AppDependencies`. Observable so screens update when the
/// shared key needs backing up.
@MainActor
@Observable
private final class EmailSession {
    var client: SudoEmailClient?
    var enforcesSingletonKeyPair = false
    var keyNeedsBackup = false
}
