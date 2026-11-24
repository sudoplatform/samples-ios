//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import PhotosUI
import SudoEmail
import SwiftUI

/// Composes and sends an email message, or saves, schedules or deletes it as a draft.
struct SendEmailMessageView: View {

    // MARK: - Properties

    /// Called once the screen should close, e.g. after sending or saving a draft. The caller closes it, as it's hosted in a
    /// UIKit navigation stack.
    let onFinished: () -> Void

    @State private var viewModel: SendEmailMessageViewModel

    @State private var isConfirmingClose = false

    @State private var isConfirmingDelete = false

    @State private var isConfirmingCancelSchedule = false

    @State private var isChoosingScheduleTime = false

    @State private var isImportingFile = false

    @State private var isPickingPhoto = false

    @State private var pickedPhoto: PhotosPickerItem?

    // MARK: - Lifecycle

    init(
        emailAddress: EmailAddress,
        inputData: SendEmailInputData?,
        replyingMessageId: String?,
        forwardingMessageId: String?,
        onFinished: @escaping () -> Void
    ) {
        self.onFinished = onFinished
        _viewModel = State(initialValue: SendEmailMessageViewModel(
            emailAddress: emailAddress,
            inputData: inputData,
            replyingMessageId: replyingMessageId,
            forwardingMessageId: forwardingMessageId
        ))
    }

    // MARK: - View

    var body: some View {
        form
            .disabled(viewModel.isLoading)
            .navigationTitle(viewModel.isDraft ? "Draft" : "New Message")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden()
            .toolbar { toolbarContent }
            .task {
                await viewModel.didAppear()
            }
            .task(id: [viewModel.to, viewModel.cc, viewModel.bcc]) {
                // Check once the user stops typing. Typing again cancels this task, and so the pending check.
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                await viewModel.checkEncryption()
            }
            .photosPicker(isPresented: $isPickingPhoto, selection: $pickedPhoto, matching: .images)
            .onChange(of: pickedPhoto) { _, item in
                guard let item else { return }
                pickedPhoto = nil
                Task {
                    await loadPhoto(item)
                }
            }
            .fileImporter(isPresented: $isImportingFile, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls):
                    urls.forEach(viewModel.didPickFile)
                case .failure(let error):
                    viewModel.present(error: "Failed to choose a file: \(error.localizedDescription)")
                }
            }
            .sheet(isPresented: $isChoosingScheduleTime) {
                ScheduleSendView { sendAt in
                    isChoosingScheduleTime = false
                    Task {
                        await viewModel.didTapSchedule(sendAt: sendAt)
                    }
                }
            }
            .confirmationDialog("Save this message as a draft?", isPresented: $isConfirmingClose, titleVisibility: .visible) {
                Button("Save Draft") {
                    Task {
                        await viewModel.didTapSaveDraft()
                    }
                }
                Button("Don't Save", role: .destructive) {
                    viewModel.didTapDiscard()
                }
            }
            .confirmationDialog("Delete this draft?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                Button("Delete Draft", role: .destructive) {
                    Task {
                        await viewModel.didConfirmDeleteDraft()
                    }
                }
            } message: {
                Text("This cannot be undone.")
            }
            .confirmationDialog("Cancel sending this message?", isPresented: $isConfirmingCancelSchedule, titleVisibility: .visible) {
                Button("Cancel Scheduled Send", role: .destructive) {
                    Task {
                        await viewModel.didConfirmCancelSchedule()
                    }
                }
            } message: {
                Text("It stays in Drafts.")
            }
            .onChange(of: viewModel.isFinished) { _, isFinished in
                if isFinished {
                    onFinished()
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

    private var form: some View {
        Form {
            if viewModel.isEndToEndEncrypted {
                Section {
                    Label("End-to-end encrypted", systemImage: "lock.fill")
                        .foregroundStyle(.tint)
                }
            }
            if let scheduledAt = viewModel.inputData?.scheduledAt {
                Section {
                    Label("Scheduled to send \(scheduledAt.formatted(date: .abbreviated, time: .shortened))", systemImage: "clock")
                }
            }
            senderSection
            Section {
                addressField("To", text: $viewModel.to)
                addressField("Cc", text: $viewModel.cc)
                addressField("Bcc", text: $viewModel.bcc)
                TextField("Subject", text: $viewModel.subject)
            } footer: {
                Text("Separate addresses with commas.")
            }
            Section {
                TextEditor(text: $viewModel.body)
                    .frame(minHeight: 200)
            } header: {
                Text("Message")
            }
            if !viewModel.attachments.isEmpty {
                attachmentsSection
            }
        }
    }

    @ViewBuilder private var senderSection: some View {
        Section {
            if viewModel.aliases.isEmpty {
                LabeledContent("From", value: viewModel.emailAddress.emailAddress)
            } else {
                Picker("From", selection: $viewModel.selectedAliasId) {
                    Text(viewModel.emailAddress.emailAddress).tag(String?.none)
                    ForEach(viewModel.aliases, id: \.id) { alias in
                        Text(alias.aliasAddress).tag(Optional(alias.id))
                    }
                }
            }
        } footer: {
            if !viewModel.aliases.isEmpty {
                Text("Send as one of this address's aliases to keep the address private.")
            }
        }
    }

    private var attachmentsSection: some View {
        Section {
            ForEach(Array(viewModel.attachments.enumerated()), id: \.offset) { _, attachment in
                HStack {
                    Label(attachment.filename ?? "Attachment", systemImage: "paperclip")
                    Spacer()
                    Button {
                        viewModel.didTapRemove(attachment)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Remove \(attachment.filename ?? "attachment")")
                }
            }
        } header: {
            Text("Attachments")
        }
    }

    private func addressField(_ title: String, text: Binding<String>) -> some View {
        TextField(title, text: text)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.emailAddress)
    }

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button {
                if viewModel.isEmpty {
                    viewModel.didTapDiscard()
                } else {
                    isConfirmingClose = true
                }
            } label: {
                Label("Close", systemImage: "chevron.backward")
            }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            attachMenu
            if viewModel.isDraft {
                draftMenu
            }
            if viewModel.isLoading {
                ProgressView()
            } else {
                Button {
                    Task {
                        await viewModel.didTapSend()
                    }
                } label: {
                    Label("Send", systemImage: "paperplane")
                }
                .disabled(!viewModel.isSendEnabled)
            }
        }
    }

    private var attachMenu: some View {
        Menu {
            // A PhotosPicker inside a Menu doesn't open reliably, as the menu closes first, so present it from the view instead.
            Button {
                isPickingPhoto = true
            } label: {
                Label("Photo", systemImage: "photo")
            }
            Button {
                isImportingFile = true
            } label: {
                Label("Document", systemImage: "doc")
            }
        } label: {
            Label("Attach", systemImage: "paperclip")
        }
    }

    private var draftMenu: some View {
        Menu {
            if viewModel.isScheduled {
                Button {
                    isConfirmingCancelSchedule = true
                } label: {
                    Label("Cancel Scheduled Send", systemImage: "clock.badge.xmark")
                }
            } else {
                Button {
                    isChoosingScheduleTime = true
                } label: {
                    Label("Schedule Send", systemImage: "clock")
                }
            }
            Button(role: .destructive) {
                isConfirmingDelete = true
            } label: {
                Label("Delete Draft", systemImage: "trash")
            }
        } label: {
            Label("Draft", systemImage: "ellipsis.circle")
        }
    }

    // MARK: - Helpers

    private func loadPhoto(_ item: PhotosPickerItem) async {
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                return viewModel.present(error: "The photo couldn't be loaded.")
            }
            viewModel.didPickImage(data: data, contentType: item.supportedContentTypes.first)
        } catch {
            viewModel.present(error: "Failed to load the photo: \(error.localizedDescription)")
        }
    }
}

/// Chooses when to send a scheduled draft.
private struct ScheduleSendView: View {

    /// Called with the chosen time.
    let onSchedule: (Date) -> Void

    @State private var sendAt = Date().addingTimeInterval(3600)

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Send at", selection: $sendAt, in: Date().addingTimeInterval(60)...)
                    .datePickerStyle(.graphical)
            }
            .navigationTitle("Schedule Send")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Schedule") {
                        onSchedule(sendAt)
                    }
                }
            }
        }
        .presentationDetents([.large])
    }
}
