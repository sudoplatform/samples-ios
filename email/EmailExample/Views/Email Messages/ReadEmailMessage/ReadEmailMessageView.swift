//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import SudoEmail
import SwiftUI

/// Shows an email message, with its attachments, and offers reply, forward and blocking the sender.
struct ReadEmailMessageView: View {

    // MARK: - Properties

    /// Called to open the compose screen, which is UIKit, so the caller pushes it.
    let onCompose: (ReadEmailMessageViewModel.ComposeRequest) -> Void

    /// Called when the screen should close, e.g. after blocking the sender.
    let onClose: () -> Void

    @State private var viewModel: ReadEmailMessageViewModel

    @State private var isConfirmingBlock = false

    // MARK: - Lifecycle

    init(
        emailMessage: EmailMessage,
        emailAddress: EmailAddress,
        scheduledAt: Date?,
        onCompose: @escaping (ReadEmailMessageViewModel.ComposeRequest) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.onCompose = onCompose
        self.onClose = onClose
        _viewModel = State(initialValue: ReadEmailMessageViewModel(emailMessage: emailMessage, emailAddress: emailAddress, scheduledAt: scheduledAt))
    }

    // MARK: - View

    var body: some View {
        content
            .navigationTitle("Message")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .disabled(!viewModel.isLoaded || viewModel.isLoading)
            .task {
                await viewModel.didAppear()
            }
            .confirmationDialog(blockTitle, isPresented: $isConfirmingBlock, titleVisibility: .visible) {
                Button("Block Sender", role: .destructive) {
                    Task {
                        await viewModel.didConfirmBlockSender()
                    }
                }
            } message: {
                Text("Email from this address will no longer be delivered.")
            }
            .onChange(of: viewModel.composeRequest) { _, composeRequest in
                guard let composeRequest else { return }
                viewModel.composeRequest = nil
                onCompose(composeRequest)
            }
            .onChange(of: viewModel.shouldClose) { _, shouldClose in
                if shouldClose {
                    onClose()
                }
            }
            .alert(viewModel.alertTitle, isPresented: $viewModel.showAlert) {
                Button("OK") {
                    viewModel.didDismissAlert()
                }
            } message: {
                Text(viewModel.alertMessage)
            }
    }

    // MARK: - Subviews

    private var blockTitle: String {
        "Block \(viewModel.emailMessage.from.first?.address ?? "the sender")?"
    }

    private var content: some View {
        List {
            headerSection
            Section {
                Text(viewModel.emailMessage.subject ?? "(No subject)")
                    .font(.headline)
            } header: {
                Text("Subject")
            }
            if !viewModel.attachments.isEmpty {
                attachmentsSection
            }
            bodySection
        }
    }

    private var headerSection: some View {
        Section {
            LabeledContent("From", value: viewModel.from)
            LabeledContent("To", value: viewModel.toAddresses.joined(separator: "\n"))
            if !viewModel.ccAddresses.isEmpty {
                LabeledContent("Cc", value: viewModel.ccAddresses.joined(separator: "\n"))
            }
            LabeledContent("Date", value: viewModel.emailMessage.createdAt.formatted(date: .abbreviated, time: .shortened))
        }
    }

    private var attachmentsSection: some View {
        Section {
            ForEach(Array(viewModel.attachments.enumerated()), id: \.offset) { _, attachment in
                Button {
                    viewModel.didTapSave(attachment)
                } label: {
                    Label(ReadEmailMessageViewModel.filename(of: attachment), systemImage: "paperclip")
                }
            }
        } header: {
            Text("Attachments")
        } footer: {
            Text("Tap an attachment to save it to the app's documents.")
        }
    }

    private var bodySection: some View {
        Section {
            if viewModel.isLoaded {
                Text(viewModel.body.isEmpty ? "(No content)" : viewModel.body)
                    .textSelection(.enabled)
            } else {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
            }
        } header: {
            Text("Message")
        }
    }

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                viewModel.didTapReply()
            } label: {
                Label("Reply", systemImage: "arrowshape.turn.up.left")
            }
            .accessibilityIdentifier("replyButton")
            Button {
                viewModel.didTapForward()
            } label: {
                Label("Forward", systemImage: "arrowshape.turn.up.right")
            }
            .accessibilityIdentifier("forwardButton")
            Button {
                isConfirmingBlock = true
            } label: {
                Label("Block Sender", systemImage: "nosign")
            }
            .accessibilityIdentifier("blockButton")
        }
    }
}
