//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import SudoEmail
import SwiftUI

/// Where the message list navigates to.
enum MessageRoute: IdentifiedRoute {
    /// Reads a message. A draft opens in the compose screen.
    case read(EmailMessage, scheduledAt: Date?)
    /// Composes a message: a new one, or a reply, forward or draft.
    case compose(ReadEmailMessageViewModel.ComposeRequest?)
    /// The email address's settings.
    case settings
    /// Creates a custom folder, or renames one.
    case customFolder(CustomFolderViewModel.Mode, name: String)

    var routeId: String {
        switch self {
        case .read(let message, _):
            return "read-\(message.id)"
        case .compose(let request):
            return "compose-\(request?.id.uuidString ?? "new")"
        case .settings:
            return "settings"
        case .customFolder(let mode, _):
            return "customFolder-\(mode)"
        }
    }
}

/// Lists an email address's messages. Tapping the title switches folder; each folder's actions are in the toolbar.
///
/// - Links To:
///     - `ReadEmailMessageView`: A user taps a message. A draft opens straight into `SendEmailMessageView`.
///     - `SendEmailMessageView`: A user taps compose, or replies to or forwards a message. It comes back here, past the message
///         being read.
///     - `EmailAddressSettingsView`: A user taps the settings button.
///     - `CustomFolderView`: A user creates or renames a custom folder.
struct EmailMessageListView: View {

    // MARK: - Properties

    @State private var viewModel: EmailMessageListViewModel

    @Environment(Router.self) private var router

    /// How deep in the navigation stack this list is, so the screens it opens can come back to it.
    @State private var depth: Int?

    @State private var isConfirmingEmptyTrash = false

    @State private var isConfirmingDeleteFolder = false

    // MARK: - Lifecycle

    init(emailAddress: EmailAddress) {
        _viewModel = State(initialValue: EmailMessageListViewModel(emailAddress: emailAddress))
    }

    // MARK: - View

    var body: some View {
        content
            .navigationTitle(viewModel.folder.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarTitleMenu { folderMenu }
            .toolbar { toolbarContent }
            .refreshable {
                await viewModel.refresh()
            }
            .recordingNavigationDepth($depth, in: router)
            .navigationDestination(for: MessageRoute.self, destination: destination)
            .task {
                await viewModel.didAppear()
            }
            .onDisappear {
                Task {
                    await viewModel.didDisappear()
                }
            }
            .confirmationDialog("Empty Trash?", isPresented: $isConfirmingEmptyTrash, titleVisibility: .visible) {
                Button("Empty Trash", role: .destructive) {
                    Task {
                        await viewModel.didConfirmEmptyTrash()
                    }
                }
            } message: {
                Text("All email messages in Trash will be permanently deleted.")
            }
            .confirmationDialog("Delete \(viewModel.folder.title)?", isPresented: $isConfirmingDeleteFolder, titleVisibility: .visible) {
                Button("Delete Folder", role: .destructive) {
                    Task {
                        await viewModel.didConfirmDeleteCustomFolder()
                    }
                }
            } message: {
                Text("Its email messages will be moved to Trash.")
            }
            .alert(viewModel.alertTitle, isPresented: $viewModel.showAlert) {
                Button("OK") {}
            } message: {
                Text(viewModel.alertMessage)
            }
    }

    // MARK: - Subviews

    @ViewBuilder private var content: some View {
        if viewModel.folder == .blocklist {
            blocklist
        } else {
            messageList
        }
    }

    private var messageList: some View {
        List {
            Section {
                ForEach(viewModel.messages, id: \.id) { message in
                    let scheduledAt = viewModel.scheduledAt(for: message)
                    NavigationLink(value: MessageRoute.read(message, scheduledAt: scheduledAt)) {
                        EmailMessageRow(message: message, scheduledAt: scheduledAt)
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            Task {
                                await viewModel.delete(message)
                            }
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            } header: {
                Text(viewModel.emailAddress.emailAddress)
                    .textCase(nil)
            }
        }
        .overlay {
            emptyState(isEmpty: viewModel.messages.isEmpty, title: "No Messages", systemImage: viewModel.folder.systemImage)
        }
    }

    private var blocklist: some View {
        List {
            Section {
                ForEach(viewModel.blockedAddresses, id: \.address) { blocked in
                    Button {
                        viewModel.toggleSelection(of: blocked.address)
                    } label: {
                        HStack {
                            Text(blocked.address)
                            Spacer()
                            if viewModel.selectedBlockedAddresses.contains(blocked.address) {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                    .foregroundStyle(.primary)
                }
            } footer: {
                if !viewModel.blockedAddresses.isEmpty {
                    Text("Choose addresses, then tap Unblock.")
                }
            }
        }
        .overlay {
            emptyState(isEmpty: viewModel.blockedAddresses.isEmpty, title: "No Blocked Addresses", systemImage: "nosign")
        }
    }

    @ViewBuilder
    private func emptyState(isEmpty: Bool, title: String, systemImage: String) -> some View {
        if isEmpty {
            if viewModel.isLoading || !viewModel.hasLoaded {
                ProgressView()
            } else {
                ContentUnavailableView(title, systemImage: systemImage)
            }
        }
    }

    @ViewBuilder private var folderMenu: some View {
        ForEach(viewModel.folders, id: \.self) { folder in
            Button {
                Task {
                    await viewModel.select(folder)
                }
            } label: {
                Label(folder.title, systemImage: folder.systemImage)
            }
        }
        Divider()
        Button {
            router.push(MessageRoute.customFolder(.create, name: ""))
        } label: {
            Label("Create Custom Folder", systemImage: "folder.badge.plus")
        }
    }

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            folderActions
            NavigationLink(value: MessageRoute.settings) {
                Label("Settings", systemImage: "gearshape")
            }
            NavigationLink(value: MessageRoute.compose(nil)) {
                Label("Compose", systemImage: "square.and.pencil")
            }
        }
    }

    @ViewBuilder private var folderActions: some View {
        switch viewModel.folder {
        case .standard(.trash):
            Button {
                isConfirmingEmptyTrash = true
            } label: {
                Label("Empty Trash", systemImage: "trash.slash")
            }
            .disabled(viewModel.messages.isEmpty || viewModel.isLoading)
        case .custom(let id, let name):
            Menu {
                Button {
                    router.push(MessageRoute.customFolder(.update(folderId: id), name: name))
                } label: {
                    Label("Rename Folder", systemImage: "pencil")
                }
                Button(role: .destructive) {
                    isConfirmingDeleteFolder = true
                } label: {
                    Label("Delete Folder", systemImage: "trash")
                }
            } label: {
                Label("Folder", systemImage: "folder.badge.gearshape")
            }
        case .blocklist:
            Button("Unblock") {
                Task {
                    await viewModel.didTapUnblock()
                }
            }
            .disabled(viewModel.selectedBlockedAddresses.isEmpty || viewModel.isLoading)
        default:
            EmptyView()
        }
    }
}

extension EmailMessageListView {

    // MARK: - Navigation

    @ViewBuilder
    private func destination(for route: MessageRoute) -> some View {
        switch route {
        case .read(let message, let scheduledAt):
            ReadEmailMessageView(
                emailMessage: message,
                emailAddress: viewModel.emailAddress,
                scheduledAt: scheduledAt,
                onCompose: { composeRequest in
                    router.push(MessageRoute.compose(composeRequest))
                },
                onClose: returnHere
            )
        case .compose(let composeRequest):
            SendEmailMessageView(
                emailAddress: viewModel.emailAddress,
                inputData: composeRequest?.input,
                replyingMessageId: composeRequest?.replyingMessageId,
                forwardingMessageId: composeRequest?.forwardingMessageId,
                onFinished: returnHere
            )
        case .settings:
            EmailAddressSettingsView(emailAddress: viewModel.emailAddress)
        case .customFolder(let mode, let name):
            CustomFolderView(mode: mode, emailAddress: viewModel.emailAddress, name: name) { folderName in
                returnHere()
                Task {
                    await viewModel.didSaveCustomFolder(named: folderName)
                }
            }
        }
    }

    /// Comes back to the list from the screens it opened, e.g. past the message being read once a reply is sent. The list
    /// refreshes as it reappears.
    private func returnHere() {
        if let depth {
            router.pop(toDepth: depth)
        } else {
            router.pop()
        }
    }
}

/// A row in the message list: who it's from or to, when, and its subject, with icons for encryption, attachments, replies and
/// forwards.
struct EmailMessageRow: View {

    /// The message to show.
    let message: EmailMessage

    /// When the message is scheduled to send, if it's a scheduled draft.
    let scheduledAt: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(Self.correspondents(of: message))
                    .font(.headline)
                    .fontWeight(message.seen ? .regular : .semibold)
                    .lineLimit(1)
                Spacer()
                Text(MessageDateFormatter.string(for: message.createdAt))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 4) {
                ForEach(Self.statusSymbols(of: message), id: \.self) { symbol in
                    Image(systemName: symbol)
                        .foregroundStyle(.tint)
                        .imageScale(.small)
                }
                Text(message.subject ?? "No Subject")
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
            }
            if let scheduledAt {
                Label("Scheduled for \(MessageDateFormatter.string(for: scheduledAt))", systemImage: "clock")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    /// Who the message is from, if received, or who it was sent to.
    static func correspondents(of message: EmailMessage) -> String {
        switch message.direction {
        case .inbound:
            let from = message.from.first.map { address in
                address.displayName.map { "\($0) <\(address.address)>" } ?? address.address
            } ?? ""
            return "From: \(from)"
        default:
            return "To: " + message.to.map { $0.displayName ?? $0.address }.joined(separator: ", ")
        }
    }

    /// The SF Symbols for the message's status: encrypted, has attachments, replied to, forwarded.
    static func statusSymbols(of message: EmailMessage) -> [String] {
        var symbols: [String] = []
        if message.encryptionStatus == .ENCRYPTED {
            symbols.append("lock.fill")
        }
        if message.hasAttachments {
            symbols.append("paperclip")
        }
        if message.repliedTo {
            symbols.append("arrowshape.turn.up.left")
        }
        if message.forwarded {
            symbols.append("arrowshape.turn.up.right")
        }
        return symbols
    }
}
