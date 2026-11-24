//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import Foundation
import Observation
import SudoEmail
import SudoLogging
import UIKit

/// Loads an email message to read, and prepares replies and forwards. A draft opens straight into the compose screen.
@Observable
@MainActor
final class ReadEmailMessageViewModel {

    // MARK: - Supplementary

    /// A request to open the compose screen.
    struct ComposeRequest: Identifiable, Equatable {
        let id = UUID()
        /// What to fill the compose screen with.
        let input: SendEmailInputData
        /// The message being replied to, if this is a reply.
        let replyingMessageId: String?
        /// The message being forwarded, if this is a forward.
        let forwardingMessageId: String?

        static func == (lhs: ComposeRequest, rhs: ComposeRequest) -> Bool {
            lhs.id == rhs.id
        }
    }

    // MARK: - Properties

    /// The message being read.
    let emailMessage: EmailMessage

    /// The email address the message belongs to.
    let emailAddress: EmailAddress

    /// When the message is scheduled to be sent, if it's a scheduled draft.
    let scheduledAt: Date?

    /// The addresses the message was sent to, as shown. A message received through an alias shows the alias.
    private(set) var toAddresses: [String]

    /// The message body as plain text.
    private(set) var body = ""

    /// The message's attachments.
    private(set) var attachments: [EmailAttachment] = []

    /// True while the message loads or the sender is being blocked.
    var isLoading = false

    /// True once the message has loaded.
    private(set) var isLoaded = false

    /// Set when the compose screen should open, for a reply, a forward or a draft.
    var composeRequest: ComposeRequest?

    /// True once the screen should close, e.g. after blocking the sender.
    var shouldClose = false

    /// True if `alertMessage` should be presented to the user.
    var showAlert = false

    /// The title of the alert to present.
    var alertTitle = ""

    /// The message to present to the user.
    var alertMessage = ""

    /// True if the screen should close once the alert is dismissed.
    @ObservationIgnored private var closesAfterAlert = false

    @ObservationIgnored private let dependencies: AppDependencies

    // MARK: - Properties: Computed

    /// True if the message is a draft, which opens in the compose screen instead.
    var isDraft: Bool {
        emailMessage.folderId.contains("DRAFTS")
    }

    /// The sender, as shown.
    var from: String {
        emailMessage.from.first.map(Self.format) ?? ""
    }

    /// The addresses copied on the message, as shown.
    var ccAddresses: [String] {
        emailMessage.cc.map(Self.format)
    }

    // MARK: - Lifecycle

    init(emailMessage: EmailMessage, emailAddress: EmailAddress, scheduledAt: Date?, dependencies: AppDependencies = AppDelegate.dependencies) {
        self.emailMessage = emailMessage
        self.emailAddress = emailAddress
        self.scheduledAt = scheduledAt
        self.dependencies = dependencies
        toAddresses = emailMessage.to.map(Self.format)
    }

    // MARK: - Actions

    /// Loads the message. A draft opens in the compose screen once its body is loaded.
    func didAppear() async {
        guard !isLoaded else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            if isDraft {
                body = try await loadDraftBody()
                isLoaded = true
                composeRequest = ComposeRequest(input: replyInput(), replyingMessageId: emailMessage.id, forwardingMessageId: nil)
                return
            }
            let input = GetEmailMessageWithBodyInput(id: emailMessage.id, emailAddressId: emailAddress.id)
            guard let messageWithBody = try await dependencies.emailClient.getEmailMessageWithBody(withInput: input) else {
                throw SudoEmailError.emailMessageNotFound
            }
            if emailMessage.hasAttachments, messageWithBody.attachments.isEmpty, messageWithBody.inlineAttachments.isEmpty {
                present(title: "An error occurred", message: "Failed to load email attachments", close: true)
                return
            }
            body = messageWithBody.isHtml ? Self.plainText(fromHtml: messageWithBody.body) : messageWithBody.body
            attachments = messageWithBody.attachments
            await showAliasAddressIfReceivedThroughOne()
            isLoaded = true
        } catch {
            Logger.sampleLogger.error("Failed to load email message: \(error)")
            guard await !dependencies.session.didExpire(after: error) else { return }
            present(title: "An error occurred", message: "Failed to load email message: \(error.localizedDescription)", close: true)
        }
    }

    /// Opens the compose screen with a reply to the sender.
    func didTapReply() {
        composeRequest = ComposeRequest(input: replyInput(), replyingMessageId: emailMessage.id, forwardingMessageId: nil)
    }

    /// Opens the compose screen with the message to forward.
    func didTapForward() {
        composeRequest = ComposeRequest(input: forwardInput(), replyingMessageId: nil, forwardingMessageId: emailMessage.id)
    }

    /// Blocks the sender, then closes the screen.
    func didConfirmBlockSender() async {
        guard let address = emailMessage.from.first?.address else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await dependencies.emailClient.blockEmailAddresses(addresses: [address])
            switch result.status {
            case .success:
                present(title: "Blocked", message: "\(address) has been blocked", close: true)
            default:
                present(title: "An error occurred", message: "Error blocking email address")
            }
        } catch {
            Logger.sampleLogger.error("Failed to block email address: \(error)")
            guard await !dependencies.session.didExpire(after: error) else { return }
            present(title: "An error occurred", message: "Error blocking email address: \(error.localizedDescription)")
        }
    }

    /// Saves an attachment to the app's documents folder.
    /// - Parameter attachment: The attachment to save.
    func didTapSave(_ attachment: EmailAttachment) {
        let filename = Self.filename(of: attachment)
        do {
            guard let data = Data(base64Encoded: attachment.data) else {
                present(title: "An error occurred", message: "Could not decode \(filename)")
                return
            }
            let directory = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            let fileURL = directory.appendingPathComponent(filename)
            try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
            present(title: "Saved", message: "Saved \(filename) at \(fileURL.path)")
        } catch {
            present(title: "An error occurred", message: "Error saving file: \(error.localizedDescription)")
        }
    }

    /// Called when the alert is dismissed, closing the screen if the alert said it would.
    func didDismissAlert() {
        if closesAfterAlert {
            shouldClose = true
        }
    }

    // MARK: - Methods: Compose

    /// The compose screen's contents for a reply. For a draft, it's the draft itself, to carry on editing.
    func replyInput() -> SendEmailInputData {
        let subject = emailMessage.subject.map { $0.hasPrefix("Re:") ? $0 : "Re: \($0)" } ?? ""
        let quotedBody = "\n\n---------------\n\n\(body)"
        let cc = emailMessage.cc.isEmpty
            ? ""
            : RFC822Util.toRfc822Address(messageAddresses: emailMessage.cc.map { EmailAddressAndName(address: $0.address) })
        if isDraft {
            return SendEmailInputData(
                draftEmailMessageId: emailMessage.id,
                to: emailMessage.to.isEmpty ? "" : RFC822Util.toRfc822Address(messageAddresses: emailMessage.to),
                cc: cc,
                subject: subject.replacingOccurrences(of: "Re:", with: ""),
                body: body,
                scheduledAt: scheduledAt,
                emailAliasId: emailMessage.emailAliasId
            )
        }
        let replyTo = emailMessage.from.isEmpty
            ? ""
            : RFC822Util.toRfc822Address(messageAddresses: emailMessage.from.map { EmailAddressAndName(address: $0.address) })
        return SendEmailInputData(to: replyTo, cc: cc, subject: subject, body: quotedBody)
    }

    /// The compose screen's contents for a forward. For a draft, it's the draft itself, to carry on editing.
    func forwardInput() -> SendEmailInputData {
        let subject = emailMessage.subject.map { $0.hasPrefix("Fwd:") ? $0 : "Fwd: \($0)" } ?? ""
        if isDraft {
            return SendEmailInputData(
                draftEmailMessageId: emailMessage.id,
                subject: subject.replacingOccurrences(of: "Fwd:", with: ""),
                body: body,
                emailAliasId: emailMessage.emailAliasId
            )
        }
        return SendEmailInputData(subject: subject, body: "\n\n---------------\n\n\(body)")
    }

    // MARK: - Helpers

    /// Loads a draft's body.
    private func loadDraftBody() async throws -> String {
        let input = GetDraftEmailMessageInput(id: emailMessage.id, emailAddressId: emailAddress.id, emailAliasId: emailMessage.emailAliasId)
        guard let draft = try await dependencies.emailClient.getDraftEmailMessage(withInput: input) else {
            throw SudoEmailError.emailMessageNotFound
        }
        return try RFC822Util.fromPlainText(draft.rfc822Data).body
    }

    /// Shows the alias address instead of the real address when the message was received through an alias. Falls back to
    /// the real address if the alias can't be found.
    private func showAliasAddressIfReceivedThroughOne() async {
        guard let aliasId = emailMessage.emailAliasId else { return }
        let aliases = try? await dependencies.emailClient.listEmailAliasesForOwner(withInput: ListEmailAliasesForOwnerInput())
        if let alias = aliases?.items.first(where: { $0.id == aliasId }) {
            toAddresses = [alias.aliasAddress]
        }
    }

    private func present(title: String, message: String, close: Bool = false) {
        alertTitle = title
        alertMessage = message
        closesAfterAlert = close
        showAlert = true
    }

    /// The name to show and save an attachment as.
    static func filename(of attachment: EmailAttachment) -> String {
        attachment.filename ?? "attachment"
    }

    /// Formats an address with its display name, if it has one.
    static func format(_ address: EmailAddressAndName) -> String {
        address.displayName.map { "\($0) <\(address.address)>" } ?? address.address
    }

    /// Converts an HTML body to plain text, falling back to the HTML if it can't be converted.
    static func plainText(fromHtml html: String) -> String {
        guard let data = html.data(using: .utf8) else { return html }
        let options: [NSAttributedString.DocumentReadingOptionKey: Any] = [
            .documentType: NSAttributedString.DocumentType.html,
            .characterEncoding: String.Encoding.utf8.rawValue
        ]
        return (try? NSAttributedString(data: data, options: options, documentAttributes: nil))?.string ?? html
    }
}
