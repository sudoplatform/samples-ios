//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import Combine
import Foundation
import Observation
import SudoEmail
import SudoLogging

/// A folder the message list can show.
enum MessageFolder: Hashable {

    /// The folders every email address has.
    enum Standard: String, CaseIterable {
        case inbox
        case sent
        case outbox
        case trash

        /// The name the service gives the folder.
        var serviceName: String {
            rawValue.uppercased()
        }

        /// The name shown to the user.
        var title: String {
            rawValue.capitalized
        }
    }

    /// One of the standard folders.
    case standard(Standard)
    /// A folder the user created.
    case custom(id: String, name: String)
    /// Drafts, which are stored separately from messages.
    case drafts
    /// Addresses the user has blocked.
    case blocklist

    /// The name shown to the user.
    var title: String {
        switch self {
        case .standard(let standard):
            return standard.title
        case .custom(_, let name):
            return name
        case .drafts:
            return "Drafts"
        case .blocklist:
            return "Blocklist"
        }
    }

    /// The SF Symbol shown for the folder.
    var systemImage: String {
        switch self {
        case .standard(.inbox):
            return "tray"
        case .standard(.sent):
            return "paperplane"
        case .standard(.outbox):
            return "tray.and.arrow.up"
        case .standard(.trash):
            return "trash"
        case .custom:
            return "folder"
        case .drafts:
            return "doc"
        case .blocklist:
            return "nosign"
        }
    }
}

/// Lists an email address's messages, folder by folder, along with its drafts and the addresses the user has blocked. Keeps the
/// list up to date while it's shown, through subscriptions to message events.
@Observable
@MainActor
final class EmailMessageListViewModel {

    // MARK: - Properties

    /// The email address whose messages are listed.
    let emailAddress: EmailAddress

    /// The email address's folders, as the service lists them.
    private(set) var emailFolders: [EmailFolder] = []

    /// The folder being shown.
    private(set) var folder: MessageFolder = .standard(.inbox)

    /// The messages in the folder, newest first. Drafts are shown as messages too.
    private(set) var messages: [EmailMessage] = []

    /// Drafts scheduled to be sent, shown in Drafts.
    private(set) var scheduledDrafts: [ScheduledDraftMessage] = []

    /// The addresses the user has blocked, shown in Blocklist.
    private(set) var blockedAddresses: [UnsealedBlockedAddress] = []

    /// The blocked addresses chosen to unblock.
    var selectedBlockedAddresses: Set<String> = []

    /// True while the folder loads, or something is being deleted or unblocked.
    var isLoading = false

    /// True once the folder has loaded at least once, so an empty list means it's empty.
    private(set) var hasLoaded = false

    /// True if `alertMessage` should be presented to the user.
    var showAlert = false

    /// The title of the alert to present.
    var alertTitle = ""

    /// The message to present to the user.
    var alertMessage = ""

    @ObservationIgnored private var subscriptions: [Subscription] = []

    @ObservationIgnored private let dependencies: AppDependencies

    // MARK: - Properties: Computed

    /// The folders to choose from: the standard ones the address has, then its custom ones, then Drafts and Blocklist.
    var folders: [MessageFolder] {
        let standard = MessageFolder.Standard.allCases.filter { standard in
            emailFolders.contains { $0.folderName.caseInsensitiveCompare(standard.serviceName) == .orderedSame }
        }
        let custom = emailFolders
            .compactMap { folder -> MessageFolder? in
                guard let name = folder.customFolderName, !name.isEmpty else { return nil }
                return .custom(id: folder.id, name: name)
            }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        return standard.map(MessageFolder.standard) + custom + [.drafts, .blocklist]
    }

    // MARK: - Lifecycle

    init(emailAddress: EmailAddress, dependencies: AppDependencies = AppDelegate.dependencies) {
        self.emailAddress = emailAddress
        self.dependencies = dependencies
    }

    // MARK: - Actions

    /// Loads the folders and the folder being shown, and starts listening for message events.
    func didAppear() async {
        await refresh()
        await subscribe()
    }

    /// Stops listening for message events.
    func didDisappear() async {
        subscriptions = []
        await dependencies.emailClient.unsubscribeAll()
    }

    /// Loads the folders, and the folder being shown, again.
    func refresh() async {
        await loadFolders()
        await loadFolder()
    }

    /// Shows another folder.
    func select(_ folder: MessageFolder) async {
        guard folder != self.folder else { return }
        self.folder = folder
        messages = []
        blockedAddresses = []
        selectedBlockedAddresses = []
        hasLoaded = false
        await loadFolder()
    }

    /// Shows a custom folder once it has been created or renamed.
    /// - Parameter name: The folder's name.
    func didSaveCustomFolder(named name: String) async {
        await loadFolders()
        if let folder = folders.first(where: { if case .custom(_, name) = $0 { return true } else { return false } }) {
            self.folder = folder
        }
        await loadFolder()
    }

    /// Loads the folder being shown.
    func loadFolder() async {
        isLoading = true
        defer {
            isLoading = false
            hasLoaded = true
        }
        do {
            switch folder {
            case .blocklist:
                blockedAddresses = try await dependencies.emailClient.getEmailAddressBlocklist().filter(\.isCompleted)
            case .drafts:
                messages = try await listDrafts()
                // Drafts still list if their schedules can't be loaded; they just don't show when they're due.
                scheduledDrafts = messages.isEmpty ? [] : ((try? await listScheduledDrafts()) ?? [])
            case .standard, .custom:
                messages = try await listMessages(in: folder)
            }
        } catch {
            Logger.sampleLogger.error("Failed to load \(folder.title): \(error)")
            guard await !dependencies.session.didExpire(after: error) else { return }
            present(message: "Failed to load \(folder.title): \(error.localizedDescription)")
        }
    }

    /// Deletes a message: moves it to Trash, or deletes it for good if it's already there. A draft is deleted.
    /// - Parameter message: The message to delete.
    func delete(_ message: EmailMessage) async {
        guard let index = messages.firstIndex(where: { $0.id == message.id }) else { return }
        // Remove it straight away, and put it back if deleting fails.
        messages.remove(at: index)
        do {
            switch folder {
            case .drafts:
                let input = DeleteDraftEmailMessagesInput(ids: [message.id], emailAddressId: emailAddress.id, emailAliasId: message.emailAliasId)
                _ = try await dependencies.emailClient.deleteDraftEmailMessages(withInput: input)
            case .standard(.trash):
                guard try await dependencies.emailClient.deleteEmailMessage(withId: message.id) != nil else {
                    throw SudoEmailError.emailMessageNotFound
                }
            default:
                let input = UpdateEmailMessagesInput(
                    ids: [message.id],
                    values: UpdateEmailMessagesValues(folderId: folderId(of: .standard(.trash)), seen: message.seen)
                )
                let result = try await dependencies.emailClient.updateEmailMessages(withInput: input)
                guard result.status == .success else {
                    throw SudoEmailError.serviceError
                }
            }
        } catch {
            Logger.sampleLogger.error("Failed to delete email message: \(error)")
            messages.insert(message, at: min(index, messages.count))
            guard await !dependencies.session.didExpire(after: error) else { return }
            present(message: "Failed to delete the message: \(error.localizedDescription)")
        }
    }

    /// Deletes every message in Trash for good.
    func didConfirmEmptyTrash() async {
        let ids = messages.map(\.id)
        guard !ids.isEmpty else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await dependencies.emailClient.deleteEmailMessages(withIds: ids)
            switch result.status {
            case .success:
                break
            case .partial:
                present(message: "Some messages couldn't be deleted.")
            default:
                present(message: "Failed to empty Trash.")
            }
        } catch {
            Logger.sampleLogger.error("Failed to empty Trash: \(error)")
            guard await !dependencies.session.didExpire(after: error) else { return }
            present(message: "Failed to empty Trash: \(error.localizedDescription)")
        }
        await loadFolder()
    }

    /// Deletes the custom folder being shown, whose messages move to Trash, then shows Inbox.
    func didConfirmDeleteCustomFolder() async {
        guard case .custom(let id, _) = folder else { return }
        isLoading = true
        do {
            _ = try await dependencies.emailClient.deleteCustomEmailFolder(
                withInput: DeleteCustomEmailFolderInput(emailFolderId: id, emailAddressId: emailAddress.id)
            )
            isLoading = false
            folder = .standard(.inbox)
            await refresh()
        } catch {
            isLoading = false
            Logger.sampleLogger.error("Failed to delete custom folder: \(error)")
            guard await !dependencies.session.didExpire(after: error) else { return }
            present(message: "Failed to delete the folder: \(error.localizedDescription)")
        }
    }

    /// Unblocks the chosen addresses.
    func didTapUnblock() async {
        let hashedValues = blockedAddresses.filter { selectedBlockedAddresses.contains($0.address) }.map(\.hashedBlockedValue)
        guard !hashedValues.isEmpty else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await dependencies.emailClient.unblockEmailAddressesByHashedValue(hashedValues: hashedValues)
            switch result.status {
            case .success:
                blockedAddresses.removeAll { selectedBlockedAddresses.contains($0.address) }
                selectedBlockedAddresses = []
            case .partial:
                present(message: "Some addresses couldn't be unblocked. Please try again.")
                blockedAddresses = try await dependencies.emailClient.getEmailAddressBlocklist().filter(\.isCompleted)
                selectedBlockedAddresses = selectedBlockedAddresses.filter { address in blockedAddresses.contains { $0.address == address } }
            default:
                present(message: "Failed to unblock. Please try again.")
            }
        } catch {
            Logger.sampleLogger.error("Failed to unblock email addresses: \(error)")
            guard await !dependencies.session.didExpire(after: error) else { return }
            present(message: "Failed to unblock: \(error.localizedDescription)")
        }
    }

    /// Chooses or unchooses a blocked address to unblock.
    func toggleSelection(of address: String) {
        if selectedBlockedAddresses.contains(address) {
            selectedBlockedAddresses.remove(address)
        } else {
            selectedBlockedAddresses.insert(address)
        }
    }

    /// When a draft is scheduled to send, if it is.
    func scheduledAt(for message: EmailMessage) -> Date? {
        guard folder == .drafts else { return nil }
        return scheduledDrafts.first { $0.id == message.id && $0.state == .scheduled }?.sendAt
    }

    // MARK: - Methods

    /// The identifier of a folder: the service's identifier where it's known, otherwise the form the service uses.
    func folderId(of folder: MessageFolder) -> String {
        switch folder {
        case .custom(let id, _):
            return id
        case .standard(let standard):
            return emailFolders.first { $0.folderName.caseInsensitiveCompare(standard.serviceName) == .orderedSame }?.id
                ?? "\(emailAddress.id)-\(standard.serviceName)"
        case .drafts, .blocklist:
            return "\(emailAddress.id)-\(folder.title.uppercased())"
        }
    }

    // MARK: - Helpers

    private func loadFolders() async {
        do {
            emailFolders = try await dependencies.emailClient.listEmailFoldersForEmailAddressId(
                withInput: ListEmailFoldersForEmailAddressIdInput(emailAddressId: emailAddress.id)
            ).items
            // A custom folder that has gone, e.g. deleted on another device, can't be shown.
            if case .custom = folder, !folders.contains(folder) {
                folder = .standard(.inbox)
            }
        } catch {
            Logger.sampleLogger.error("Failed to list email folders: \(error)")
        }
    }

    private func listMessages(in folder: MessageFolder) async throws -> [EmailMessage] {
        let result = try await dependencies.emailClient.listEmailMessagesForEmailFolderId(
            withInput: ListEmailMessagesForEmailFolderIdInput(emailFolderId: folderId(of: folder))
        )
        switch result {
        case .success(let success):
            return success.items.sortedByCreatedDescending()
        case .partial(let partial):
            present(message: "Some messages couldn't be loaded: \(partial.failed.map(\.partial.id))")
            return partial.items.sortedByCreatedDescending()
        @unknown default:
            return []
        }
    }

    private func listDrafts() async throws -> [EmailMessage] {
        var metadata: [DraftEmailMessageMetadata] = []
        var nextToken: String?
        repeat {
            let page = try await dependencies.emailClient.listDraftEmailMessageMetadataForEmailAddressId(
                withInput: ListDraftEmailMessageMetadataForEmailAddressIdInput(emailAddressId: emailAddress.id, limit: 20, nextToken: nextToken)
            )
            metadata.append(contentsOf: page.items)
            nextToken = page.nextToken
        } while nextToken != nil

        var drafts: [EmailMessage] = []
        for item in metadata {
            let input = GetDraftEmailMessageInput(id: item.id, emailAddressId: emailAddress.id, emailAliasId: item.emailAliasId)
            guard let draft = try await dependencies.emailClient.getDraftEmailMessage(withInput: input) else { continue }
            do {
                drafts.append(try message(from: draft))
            } catch {
                Logger.sampleLogger.error("Failed to parse draft \(draft.id): \(error)")
            }
        }
        return drafts.sortedByCreatedDescending()
    }

    private func listScheduledDrafts() async throws -> [ScheduledDraftMessage] {
        var scheduled: [ScheduledDraftMessage] = []
        var nextToken: String?
        repeat {
            let page = try await dependencies.emailClient.listScheduledDraftMessagesForEmailAddressId(
                withInput: ListScheduledDraftMessagesForEmailAddressIdInput(
                    emailAddressId: emailAddress.id,
                    limit: 10,
                    nextToken: nextToken,
                    filter: ScheduledDraftMessageFilter(state: .notEqual(.cancelled))
                )
            )
            scheduled.append(contentsOf: page.items)
            nextToken = page.nextToken
        } while nextToken != nil
        return scheduled
    }

    /// Wraps a draft as a message, so it can be listed and opened like one.
    private func message(from draft: DraftEmailMessage) throws -> EmailMessage {
        let parsed = try RFC822Util.fromPlainText(draft.rfc822Data)
        let from = EmailAddressAndName(address: parsed.from)
        return EmailMessage(
            id: draft.id,
            clientRefId: "draftClientRefId",
            owner: "draftOwnerId",
            owners: [.init(id: "draftOwnerId", issuer: "drafts")],
            emailAddressId: emailAddress.id,
            emailAliasId: draft.emailAliasId,
            folderId: folderId(of: .drafts),
            previousFolderId: nil,
            createdAt: draft.updatedAt,
            updatedAt: draft.updatedAt,
            sortDate: draft.updatedAt,
            seen: true,
            repliedTo: false,
            forwarded: false,
            direction: .outbound,
            state: .undelivered,
            version: 1,
            size: Double(draft.rfc822Data.count),
            from: [from],
            replyTo: [from],
            to: parsed.to.map { EmailAddressAndName(address: $0) },
            cc: parsed.cc.map { EmailAddressAndName(address: $0) },
            bcc: parsed.bcc.map { EmailAddressAndName(address: $0) },
            subject: parsed.subject,
            hasAttachments: false,
            encryptionStatus: .UNENCRYPTED,
            date: nil
        )
    }

    /// Listens for messages being created, deleted or updated, and reloads the folder when they are.
    private func subscribe() async {
        guard subscriptions.isEmpty else { return }
        do {
            for notificationType in [SubscriptionNotificationType.messageCreated, .messageDeleted, .messageUpdated] {
                let subscription = try await Subscription(client: dependencies.emailClient, notificationType: notificationType)
                subscription.messageCancellable = subscription.messagesSubject
                    .filter { !$0.isEmpty }
                    .sink(receiveCompletion: { _ in }, receiveValue: { [weak self] _ in
                        Task { @MainActor in
                            await self?.didReceiveMessageEvent()
                        }
                    })
                subscriptions.append(subscription)
            }
        } catch {
            Logger.sampleLogger.error("Failed to subscribe to email message events: \(error)")
            present(message: "Failed to subscribe to email message events, so the list won't update by itself. Pull to refresh.")
        }
    }

    private func didReceiveMessageEvent() async {
        switch folder {
        case .standard, .custom:
            guard let messages = try? await listMessages(in: folder) else { return }
            self.messages = messages
        case .drafts, .blocklist:
            break
        }
    }

    private func present(message: String) {
        alertTitle = "An error occurred"
        alertMessage = message
        showAlert = true
    }
}

extension UnsealedBlockedAddress {

    /// True if the blocked address could be unsealed, so it can be shown. One that couldn't, e.g. because its key is missing,
    /// can only be unblocked by its hashed value.
    var isCompleted: Bool {
        if case .completed = status {
            return true
        }
        return false
    }
}
