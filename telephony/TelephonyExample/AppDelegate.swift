//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import SudoLogging
@preconcurrency import SudoUser
import UIKit
import UserNotifications

/// Whilst this app is a SwiftUI app, the app delegate is used to set up the Sudo Platform clients at launch, and to register for
/// push notifications.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {

    // MARK: - Properties: Static

    static var dependencies: AppDependencies!

    // MARK: - Lifecycle

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        Logger.sampleLogger.info("didFinishLaunchingWithOptions")
        do {
            AppDelegate.dependencies = try AppDependencies()
        } catch let error as SudoUserClientError {
            switch error {
            case .invalidConfig:
                fatalError("Make sure the file config/sudoplatformconfig.json exists in the project directory (see README.md).")
            default:
                fatalError(error.localizedDescription)
            }
        } catch {
            fatalError(error.localizedDescription)
        }

        UNUserNotificationCenter.current().delegate = self
        if AppDelegate.dependencies.pushNotifications.isSupported {
            Task {
                await requestNotificationAuthorization()
                application.registerForRemoteNotifications()
            }
        }
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task {
            await AppDelegate.dependencies.pushNotifications.didReceive(deviceToken: deviceToken)
        }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Logger.sampleLogger.error("Failed to register for remote notifications: \(error)")
    }

    // MARK: - Helpers

    /// Asks the user to allow notification alerts. The device still registers with APNs if they decline, but nothing is shown.
    private func requestNotificationAuthorization() async {
        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])
            Logger.sampleLogger.info("Notification authorization granted: \(granted)")
        } catch {
            Logger.sampleLogger.error("Failed to request notification authorization: \(error)")
        }
    }
}

// MARK: - Conformance: UNUserNotificationCenterDelegate

extension AppDelegate: UNUserNotificationCenterDelegate {

    /// Shows notifications while the app is in the foreground too, so they can be tested without leaving the app.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
