//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import SudoNotificationExtension
import SudoTelephonyNotificationExtension
import UserNotifications

/// Decrypts telephony push notifications and shows the sender and a preview of the message in place of the service's placeholder
/// text. Anything it can't decode is shown as it arrived.
///
/// Uses the same key namespace as the app, `KeyNamespaces.telephony`, and the same keychain access group, so it can read the app's
/// phone number keys.
final class NotificationService: UNNotificationServiceExtension {

    // MARK: - Properties

    /// The notification as modified so far, delivered if the system stops the extension before it finishes.
    private var bestAttemptContent: UNMutableNotificationContent?

    private var contentHandler: ((UNNotificationContent) -> Void)?

    // MARK: - Overrides

    override func didReceive(
        _ request: UNNotificationRequest,
        withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
    ) {
        self.contentHandler = contentHandler
        guard let content = request.content.mutableCopy() as? UNMutableNotificationContent else {
            contentHandler(request.content)
            return
        }
        bestAttemptContent = content

        guard
            let notifiableClient = try? DefaultSudoNotifiableClient(
                notifiableClients: [DefaultSudoTelephonyNotifiableClient(keyNamespace: KeyNamespaces.telephony)]
            ),
            let data = notifiableClient.extractData(fromNotificationContent: content),
            let message = notifiableClient.decodeData(data: data) as? PhoneMessageReceivedNotification
        else {
            contentHandler(content)
            return
        }

        content.title = message.remotePhoneNumber
        content.body = Self.body(of: message)
        content.threadIdentifier = message.conversationId
        contentHandler(content)
    }

    override func serviceExtensionTimeWillExpire() {
        if let contentHandler, let bestAttemptContent {
            contentHandler(bestAttemptContent)
        }
    }

    // MARK: - Helpers

    /// The message preview, marked when the service shortened it or left out media.
    private static func body(of message: PhoneMessageReceivedNotification) -> String {
        var body = message.bodyPreview
        if message.bodyTruncated {
            body += "…"
        }
        if message.mediaOmitted {
            body += body.isEmpty ? "Media message" : " (media)"
        }
        return body
    }
}
