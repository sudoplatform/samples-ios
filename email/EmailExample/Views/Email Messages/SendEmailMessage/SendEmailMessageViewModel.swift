//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import Foundation
import Observation
import SudoEmail
import SudoLogging
import UniformTypeIdentifiers

/// Composes an email message: a new one, a reply or forward, or a draft being carried on with. Sends it from the email address
/// or one of its aliases, or saves, schedules or deletes it as a draft.
@Observable
@MainActor
final class SendEmailMessageViewModel {

    // MARK: - Supplementary

    /// The signature a new message starts with.
    static let signature = "\n\nSent from Sudo Platform Email Sample App"

    // MARK: - Properties

    /// The email address the message is sent from.
    let emailAddress: EmailAddress

    /// What the compose screen was opened with, e.g. a reply or a draft.
    let inputData: SendEmailInputData?

    /// The message being replied to, if this is a reply.
    let replyingMessageId: String?

    /// The message being forwarded, if this is a forward.
    let forwardingMessageId: String?

    /// Recipients, separated by commas.
    var to: String

    /// Copied recipients, separated by commas.
    var cc: String

    /// Blind copied recipients, separated by commas.
    var bcc = ""

    /// The message subject.
    var subject: String

    /// The message body.
    var body: String

    /// Files to send with the message.
    private(set) var attachments: [EmailAttachment] = []

    /// The email address's enabled aliases, which the message can be sent as instead.
    private(set) var aliases: [EmailAlias] = []

    /// The identifier of the alias to send as, or `nil` to send as the email address.
    var selectedAliasId: String?

    /// True if every recipient can receive end-to-end encrypted email, so the message will be encrypted.
    private(set) var isEndToEndEncrypted = false

    /// True while the message is being sent, or the draft saved, scheduled or deleted.
    var isLoading = false

    /// True once the screen should close, e.g. after sending.
    var isFinished = false

    /// True if `alertMessage` should be presented to the user.
    var showAlert = false

    /// The title of the alert to present.
    var alertTitle = ""

    /// The message to present to the user.
    var alertMessage = ""

    /// True if the screen should close once the alert is dismissed.
    @ObservationIgnored private var finishesAfterAlert = false

    @ObservationIgnored private let dependencies: AppDependencies

    // MARK: - Properties: Computed

    /// True if the message is a saved draft, which can be deleted or scheduled.
    var isDraft: Bool {
        inputData?.draftEmailMessageId != nil
    }

    /// True if the draft is scheduled to be sent.
    var isScheduled: Bool {
        inputData?.scheduledAt != nil
    }

    /// The alias the message is sent as, if any.
    var selectedAlias: EmailAlias? {
        aliases.first { $0.id == selectedAliasId }
    }

    /// The alias identifier to use for draft operations: the chosen alias, or the one the draft was saved with.
    var draftAliasId: String? {
        selectedAliasId ?? inputData?.emailAliasId
    }

    /// True if there's a recipient and nothing is in progress.
    var isSendEnabled: Bool {
        !to.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isLoading
    }

    /// True if nothing has been entered.
    var isEmpty: Bool {
        [to, cc, bcc, subject].allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            && (body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || body == Self.signature)
            && attachments.isEmpty
    }

    // MARK: - Lifecycle

    /// - Parameters:
    ///   - emailAddress: The email address to send from.
    ///   - inputData: What to fill the form with, e.g. for a reply or a draft.
    ///   - replyingMessageId: The message being replied to, if this is a reply.
    ///   - forwardingMessageId: The message being forwarded, if this is a forward.
    ///   - dependencies: The app's dependencies.
    init(
        emailAddress: EmailAddress,
        inputData: SendEmailInputData? = nil,
        replyingMessageId: String? = nil,
        forwardingMessageId: String? = nil,
        dependencies: AppDependencies = AppDelegate.dependencies
    ) {
        self.emailAddress = emailAddress
        self.inputData = inputData
        self.replyingMessageId = replyingMessageId
        self.forwardingMessageId = forwardingMessageId
        self.dependencies = dependencies
        to = inputData?.to ?? ""
        cc = inputData?.cc ?? ""
        subject = inputData?.subject ?? ""
        let body = inputData?.body ?? ""
        self.body = body.isEmpty ? Self.signature : body
        selectedAliasId = inputData?.emailAliasId
    }

    // MARK: - Actions

    /// Loads the aliases the message can be sent as.
    func didAppear() async {
        await loadAliases()
    }

    /// Loads the email address's enabled aliases. A draft saved with an alias keeps it, unless another has been chosen.
    /// Aliases are only requested when the environment has them enabled.
    func loadAliases() async {
        do {
            guard try await dependencies.emailClient.getConfigurationData().emailAliasesEnabled else {
                aliases = []
                selectedAliasId = nil
                return
            }
            let output = try await dependencies.emailClient.listEmailAliasesForOwner(withInput: ListEmailAliasesForOwnerInput())
            aliases = output.items.filter { $0.realAddress == emailAddress.emailAddress && $0.status == .enabled }
            if let selectedAliasId, !aliases.contains(where: { $0.id == selectedAliasId }) {
                self.selectedAliasId = nil
            }
        } catch {
            // Aliases are optional for sending, so carry on without them.
            Logger.sampleLogger.error("Failed to load email aliases: \(error)")
        }
    }

    /// Checks whether every recipient can receive end-to-end encrypted email. The view calls this once the user stops typing.
    func checkEncryption() async {
        let fields = [to, cc, bcc].filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !fields.isEmpty, fields.allSatisfy(Self.isValidAddressList) else {
            isEndToEndEncrypted = false
            return
        }
        let addresses = fields.flatMap(Self.addresses).map(\.address)
        do {
            let publicInfo = try await dependencies.emailClient.lookupEmailAddressesPublicInfo(
                withInput: LookupEmailAddressesPublicInfoInput(emailAddresses: addresses)
            )
            isEndToEndEncrypted = addresses.allSatisfy { address in
                publicInfo.contains { $0.emailAddress == address && $0.enableEncryption }
            }
        } catch {
            Logger.sampleLogger.error("Failed to look up recipients' encryption: \(error)")
            isEndToEndEncrypted = false
        }
    }

    /// Sends the message, as the chosen alias if there is one, then deletes the draft it came from.
    func didTapSend() async {
        guard Self.isValidAddressList(to) else {
            return present(title: "Invalid Address", message: "Check the To addresses.")
        }
        guard cc.isEmpty || Self.isValidAddressList(cc) else {
            return present(title: "Invalid Address", message: "Check the Cc addresses.")
        }
        guard bcc.isEmpty || Self.isValidAddressList(bcc) else {
            return present(title: "Invalid Address", message: "Check the Bcc addresses.")
        }
        isLoading = true
        defer { isLoading = false }
        do {
            if let alias = selectedAlias {
                Logger.sampleLogger.info("Sending email message as alias...")
                let input = SendEmailMessageInput(
                    senderAliasId: alias.id,
                    emailMessageHeader: header(from: EmailAddressAndName(address: alias.aliasAddress)),
                    body: body,
                    attachments: attachments
                )
                _ = try await dependencies.emailClient.sendEmailMessageViaAlias(withInput: input)
            } else {
                Logger.sampleLogger.info("Sending email message...")
                let input = SendEmailMessageInput(
                    senderEmailAddressId: emailAddress.id,
                    emailMessageHeader: header(from: EmailAddressAndName(address: emailAddress.emailAddress, displayName: emailAddress.displayName)),
                    body: body,
                    attachments: attachments,
                    replyingMessageId: replyingMessageId,
                    forwardingMessageId: forwardingMessageId
                )
                _ = try await dependencies.emailClient.sendEmailMessage(withInput: input)
            }
        } catch {
            Logger.sampleLogger.error("Failed to send email message: \(error)")
            guard await !dependencies.session.didExpire(after: error) else { return }
            return present(title: "An error occurred", message: "Failed to send email message: \(error.localizedDescription)")
        }
        // The message has been sent, so a failure to delete the draft is reported but doesn't stop the screen closing.
        if await deleteDraftIfAny() {
            isFinished = true
        }
    }

    /// Saves the message as a draft, updating the draft it came from if there is one.
    func didTapSaveDraft() async {
        guard !isEmpty else {
            return present(title: "Nothing to Save", message: "The message is empty, so no draft was saved.", finish: true)
        }
        let message = BasicRFC822Message(
            from: emailAddress.emailAddress,
            to: Self.addresses(from: to).map(\.description),
            cc: Self.addresses(from: cc).map(\.description),
            bcc: Self.addresses(from: bcc).map(\.description),
            subject: subject,
            body: body
        )
        guard let data = RFC822Util.fromBasicRFC822(message) else {
            return present(title: "An error occurred", message: "Unable to build the draft message.")
        }
        isLoading = true
        defer { isLoading = false }
        do {
            if let draftId = inputData?.draftEmailMessageId {
                let input = UpdateDraftEmailMessageInput(
                    id: draftId,
                    rfc822Data: data,
                    senderEmailAddressId: emailAddress.id,
                    emailAliasId: selectedAliasId
                )
                _ = try await dependencies.emailClient.updateDraftEmailMessage(withInput: input)
            } else {
                let input = CreateDraftEmailMessageInput(rfc822Data: data, senderEmailAddressId: emailAddress.id, emailAliasId: selectedAliasId)
                _ = try await dependencies.emailClient.createDraftEmailMessage(withInput: input)
            }
            isFinished = true
        } catch {
            Logger.sampleLogger.error("Failed to save draft: \(error)")
            guard await !dependencies.session.didExpire(after: error) else { return }
            present(title: "An error occurred", message: "Failed to save draft email message: \(error.localizedDescription)")
        }
    }

    /// Closes without saving.
    func didTapDiscard() {
        isFinished = true
    }

    /// Deletes the draft, then closes.
    func didConfirmDeleteDraft() async {
        isLoading = true
        defer { isLoading = false }
        if await deleteDraftIfAny() {
            isFinished = true
        }
    }

    /// Schedules the draft to be sent.
    /// - Parameter sendAt: When to send it. Must be in the future.
    func didTapSchedule(sendAt: Date) async {
        guard let draftId = inputData?.draftEmailMessageId else { return }
        guard sendAt > Date() else {
            return present(title: "Invalid Time", message: "Choose a time in the future.")
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let input = ScheduleSendDraftMessageInput(id: draftId, emailAddressId: emailAddress.id, emailAliasId: draftAliasId, sendAt: sendAt)
            _ = try await dependencies.emailClient.scheduleSendDraftMessage(withInput: input)
            isFinished = true
        } catch {
            Logger.sampleLogger.error("Failed to schedule draft: \(error)")
            guard await !dependencies.session.didExpire(after: error) else { return }
            present(title: "An error occurred", message: "Failed to schedule message: \(error.localizedDescription)")
        }
    }

    /// Cancels sending the scheduled draft, which stays a draft.
    func didConfirmCancelSchedule() async {
        guard let draftId = inputData?.draftEmailMessageId else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let input = CancelScheduledDraftMessageInput(id: draftId, emailAddressId: emailAddress.id, emailAliasId: draftAliasId)
            _ = try await dependencies.emailClient.cancelScheduledDraftMessage(withInput: input)
            isFinished = true
        } catch {
            Logger.sampleLogger.error("Failed to cancel scheduled draft: \(error)")
            guard await !dependencies.session.didExpire(after: error) else { return }
            present(title: "An error occurred", message: "Failed to cancel sending: \(error.localizedDescription)")
        }
    }

    /// Attaches a file. A file with the same name replaces the one already attached.
    /// - Parameter fileURL: The file to attach.
    func didPickFile(at fileURL: URL) {
        let isScoped = fileURL.startAccessingSecurityScopedResource()
        defer {
            if isScoped {
                fileURL.stopAccessingSecurityScopedResource()
            }
        }
        do {
            let data = try Data(contentsOf: fileURL)
            addAttachment(Self.attachment(named: fileURL.lastPathComponent, data: data))
        } catch {
            present(title: "An error occurred", message: "Failed to read \(fileURL.lastPathComponent): \(error.localizedDescription)")
        }
    }

    /// Attaches an image picked from the photo library.
    /// - Parameters:
    ///   - data: The image data.
    ///   - contentType: The image's type, which sets the file extension.
    func didPickImage(data: Data, contentType: UTType?) {
        let fileExtension = contentType?.preferredFilenameExtension ?? "jpg"
        let number = attachments.count + 1
        addAttachment(Self.attachment(named: "Image \(number).\(fileExtension)", data: data))
    }

    /// Removes an attachment.
    func didTapRemove(_ attachment: EmailAttachment) {
        attachments.removeAll { $0.filename == attachment.filename }
    }

    /// Presents an error from outside the view model, e.g. a picker failing.
    func present(error message: String) {
        present(title: "An error occurred", message: message)
    }

    /// Called when the alert is dismissed, closing the screen if the alert said it would.
    func didDismissAlert() {
        if finishesAfterAlert {
            isFinished = true
        }
    }

    // MARK: - Methods: Addresses

    /// Splits a comma separated list of addresses.
    static func addresses(from list: String) -> [EmailAddressAndName] {
        list.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { EmailAddressAndName(address: $0) }
    }

    /// True if a comma separated list has at least one address, and every address is valid.
    static func isValidAddressList(_ list: String) -> Bool {
        let addresses = addresses(from: list)
        return !addresses.isEmpty && addresses.allSatisfy { isValidEmail($0.address) }
    }

    /// True if an address is valid, either on its own or as `Display Name <address>`.
    static func isValidEmail(_ address: String) -> Bool {
        let pattern = address.contains(" ") ? "^.*<.+@[^.].*.[a-z]{2,}>$" : "^.+@[^.].*.[a-z]{2,}$"
        return address.range(of: pattern, options: .regularExpression) != nil
    }

    /// Builds an attachment, working out its MIME type from the file extension.
    static func attachment(named filename: String, data: Data) -> EmailAttachment {
        let mimetype = UTType(filenameExtension: (filename as NSString).pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        return EmailAttachment(filename: filename, mimetype: mimetype, inlineAttachment: false, data: data)
    }

    // MARK: - Helpers

    private func header(from sender: EmailAddressAndName) -> InternetMessageFormatHeader {
        InternetMessageFormatHeader(
            from: sender,
            to: Self.addresses(from: to),
            cc: Self.addresses(from: cc),
            bcc: Self.addresses(from: bcc),
            subject: subject
        )
    }

    private func addAttachment(_ attachment: EmailAttachment) {
        attachments.removeAll { $0.filename == attachment.filename }
        attachments.append(attachment)
    }

    /// Deletes the draft the message came from, if any.
    /// - Returns: False if deleting failed, which has been presented to the user.
    private func deleteDraftIfAny() async -> Bool {
        guard let draftId = inputData?.draftEmailMessageId else { return true }
        do {
            let input = DeleteDraftEmailMessagesInput(ids: [draftId], emailAddressId: emailAddress.id, emailAliasId: draftAliasId)
            _ = try await dependencies.emailClient.deleteDraftEmailMessages(withInput: input)
            return true
        } catch {
            Logger.sampleLogger.error("Failed to delete draft: \(error)")
            present(title: "An error occurred", message: "Failed to delete draft email message: \(error.localizedDescription)", finish: true)
            return false
        }
    }

    private func present(title: String, message: String, finish: Bool = false) {
        alertTitle = title
        alertMessage = message
        finishesAfterAlert = finish
        showAlert = true
    }
}
