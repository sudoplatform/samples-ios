//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import SudoEmail
@preconcurrency import SudoProfiles
import SwiftUI

/// Where a Sudo's screen navigates to.
enum SudoRoute: IdentifiedRoute {
    case editSudo(Sudo)
    case createEmailAddress(Sudo)
    case createEmailAlias(Sudo)
    case updateEmailAlias(EmailAlias)
    case emailMessages(EmailAddress)

    var routeId: String {
        switch self {
        case .editSudo(let sudo):
            return "editSudo-\(sudo.id)"
        case .createEmailAddress(let sudo):
            return "createEmailAddress-\(sudo.id)"
        case .createEmailAlias(let sudo):
            return "createEmailAlias-\(sudo.id)"
        case .updateEmailAlias(let alias):
            return "updateEmailAlias-\(alias.id)"
        case .emailMessages(let emailAddress):
            return "emailMessages-\(emailAddress.id)"
        }
    }
}

/// Shows a Sudo: its email addresses and its email aliases, with buttons to edit and delete it.
struct SudoDetailView: View {

    // MARK: - Properties

    /// Called with the updated Sudo once it has been edited.
    let onUpdated: (Sudo) -> Void

    /// Called once the Sudo has been deleted, before this view is closed.
    let onDeleted: (Sudo) -> Void

    @State private var viewModel: SudoDetailViewModel

    @Environment(Router.self) private var router

    // MARK: - Lifecycle

    init(sudo: Sudo, onUpdated: @escaping (Sudo) -> Void, onDeleted: @escaping (Sudo) -> Void) {
        self.onUpdated = onUpdated
        self.onDeleted = onDeleted
        _viewModel = State(initialValue: SudoDetailViewModel(sudo: sudo))
    }

    // MARK: - View

    var body: some View {
        List {
            emailAddressesSection
            emailAliasesSection
        }
        .disabled(viewModel.isLoading)
        .overlay {
            if viewModel.isLoading {
                ProgressView()
            }
        }
        .navigationTitle(viewModel.sudo.label ?? "New Sudo")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink(value: SudoRoute.editSudo(viewModel.sudo)) {
                    Label("Edit Sudo", systemImage: "pencil")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Delete Sudo", systemImage: "trash", role: .destructive, action: viewModel.didTapDelete)
                    .tint(.red)
            }
        }
        .task {
            await viewModel.didAppear()
        }
        .refreshable {
            await viewModel.didAppear()
        }
        .navigationDestination(for: SudoRoute.self, destination: destination)
        .onChange(of: viewModel.isDeleted) { _, isDeleted in
            guard isDeleted else { return }
            onDeleted(viewModel.sudo)
            router.pop()
        }
        .deleteSudoConfirmation(isPresented: $viewModel.showDeleteConfirmation) {
            Task {
                await viewModel.didConfirmDelete()
            }
        }
        .alert(
            "Delete \(viewModel.emailAddressPendingDeletion?.emailAddress ?? "Email Address")?",
            isPresented: Binding(
                get: { viewModel.emailAddressPendingDeletion != nil },
                set: { if !$0 { viewModel.emailAddressPendingDeletion = nil } }
            )
        ) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                Task {
                    await viewModel.didConfirmDeleteEmailAddress()
                }
            }
        } message: {
            Text("All of its email will be deleted too. This cannot be undone.")
        }
        .alert(
            "Enter Verification Code",
            isPresented: Binding(
                get: { viewModel.aliasPendingVerification != nil },
                set: { if !$0 { viewModel.aliasPendingVerification = nil } }
            )
        ) {
            TextField("Verification code", text: $viewModel.verificationCode)
                .keyboardType(.numberPad)
            Button("Cancel", role: .cancel) {}
            Button("Confirm") {
                Task {
                    await viewModel.didSubmitVerificationCode()
                }
            }
            .disabled(!viewModel.isVerificationCodeValid)
        } message: {
            Text("Enter the 6-digit code sent to \(viewModel.aliasPendingVerification?.realAddress ?? "your email").")
        }
        .alert(viewModel.alertTitle, isPresented: $viewModel.showAlert) {
            Button("OK") {}
        } message: {
            Text(viewModel.alertMessage)
        }
        .toast($viewModel.toastMessage)
    }

    // MARK: - Subviews

    private var emailAddressesSection: some View {
        Section {
            if viewModel.isLoadingEmailAddresses && viewModel.emailAddresses.isEmpty {
                LoadingRow(title: "Loading email addresses…")
            } else {
                ForEach(viewModel.emailAddresses, id: \.id) { emailAddress in
                    NavigationLink(value: SudoRoute.emailMessages(emailAddress)) {
                        HStack {
                            copyButton(for: emailAddress.emailAddress)
                            if let displayName = emailAddress.displayName, !displayName.isEmpty {
                                Text("\(displayName)  <\(emailAddress.emailAddress)>")
                                    .lineLimit(1)
                            } else {
                                Text(emailAddress.emailAddress)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) {
                            viewModel.didSwipeToDelete(emailAddress)
                        }
                    }
                }
                NavigationLink(value: SudoRoute.createEmailAddress(viewModel.sudo)) {
                    Label("Create Email Address", systemImage: "plus")
                }
            }
        } header: {
            Text("Email Addresses")
        }
    }

    private var emailAliasesSection: some View {
        Section {
            if viewModel.isLoadingEmailAliases && viewModel.emailAliases.isEmpty {
                LoadingRow(title: "Loading email aliases…")
            } else if !viewModel.aliasesEnabled {
                Text("Email aliases are not configured for this environment, so they can't be created.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(viewModel.emailAliases, id: \.id) { alias in
                    aliasRow(alias)
                }
                NavigationLink(value: SudoRoute.createEmailAlias(viewModel.sudo)) {
                    Label("Create Email Alias", systemImage: "plus")
                }
            }
        } header: {
            Text("Email Aliases")
        } footer: {
            if viewModel.aliasesEnabled && !viewModel.isLoadingEmailAliases {
                Text("An alias forwards email to one of your email addresses, or to an address outside the platform.")
            }
        }
    }

    @ViewBuilder
    private func aliasRow(_ alias: EmailAlias) -> some View {
        Group {
            if viewModel.needsVerification(alias) {
                HStack {
                    copyButton(for: alias.aliasAddress)
                    Button {
                        Task {
                            await viewModel.startVerification(of: alias)
                        }
                    } label: {
                        EmailAliasRow(alias: alias)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.primary)
                }
            } else {
                NavigationLink(value: SudoRoute.updateEmailAlias(alias)) {
                    HStack {
                        copyButton(for: alias.aliasAddress)
                        EmailAliasRow(alias: alias)
                    }
                }
            }
        }
        .swipeActions(allowsFullSwipe: false) {
            ForEach(viewModel.actions(for: alias)) { action in
                Button(action.rawValue, role: action == .delete ? .destructive : nil) {
                    Task {
                        await viewModel.perform(action, on: alias)
                    }
                }
                .tint(Self.tint(for: action))
            }
        }
    }

    /// An icon button that copies `address`, kept separate from the row's own tap.
    private func copyButton(for address: String) -> some View {
        Button("Copy \(address)", systemImage: "doc.on.doc") {
            viewModel.didTapCopy(address)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }

    private static func tint(for action: SudoDetailViewModel.AliasAction) -> Color {
        switch action {
        case .verify:
            return .blue
        case .enable:
            return .green
        case .disable:
            return .orange
        case .delete:
            return .red
        }
    }

    // MARK: - Navigation

    @ViewBuilder
    private func destination(for route: SudoRoute) -> some View {
        switch route {
        case .editSudo(let sudo):
            EditSudoView(sudo: sudo) { updatedSudo in
                viewModel.didUpdateSudo(updatedSudo)
                onUpdated(updatedSudo)
                router.pop()
            }
        case .createEmailAddress(let sudo):
            CreateEmailAddressView(sudo: sudo, onCreated: { _ in router.pop() }, onClose: { router.pop() })
        case .createEmailAlias(let sudo):
            CreateEmailAliasView(sudo: sudo, onCreated: { _ in router.pop() }, onClose: { router.pop() })
        case .updateEmailAlias(let alias):
            UpdateEmailAliasView(emailAlias: alias) { _ in
                router.pop()
            }
        case .emailMessages(let emailAddress):
            EmailMessageListView(emailAddress: emailAddress)
        }
    }
}

/// A row showing an alias, where it forwards to, its status, metadata and expiry.
struct EmailAliasRow: View {

    /// The alias to show.
    let alias: EmailAlias

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(alias.aliasAddress)
                    .lineLimit(1)
                Text(Self.details(of: alias))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            if alias.realAddressType == .external {
                Spacer()
                Text(Self.statusTitle(of: alias).uppercased())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Self.statusColor(of: alias))
            }
        }
    }

    /// Where the alias forwards to, its status, metadata and expiry, separated by dots.
    static func details(of alias: EmailAlias) -> String {
        var parts = [alias.realAddress, statusTitle(of: alias)]
        if let metadata = alias.metadata, !metadata.isEmpty {
            let text = metadata.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: ", ")
            parts.append(text.count > 30 ? String(text.prefix(30)) + "…" : text)
        }
        if let expiresAt = alias.expiresAt {
            parts.append("Expires: \(expiresAt.getFormattedDate(format: "yyyy-MM-dd"))")
        }
        return parts.joined(separator: " · ")
    }

    /// The alias's status, e.g. "Pending".
    static func statusTitle(of alias: EmailAlias) -> String {
        switch alias.status {
        case .pending:
            return "Pending"
        case .enabled:
            return "Enabled"
        case .disabled:
            return "Disabled"
        case .locked:
            return "Locked"
        }
    }

    private static func statusColor(of alias: EmailAlias) -> Color {
        switch alias.status {
        case .pending:
            return .orange
        case .enabled:
            return .green
        case .disabled, .locked:
            return .gray
        }
    }
}

/// A row with a spinner, shown while a section loads.
struct LoadingRow: View {

    let title: String

    var body: some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            ProgressView()
        }
    }
}
