//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

@preconcurrency import SudoProfiles
import SwiftUI

/// Where Home navigates to.
enum HomeRoute: IdentifiedRoute {
    case sudo(Sudo)
    case createSudo
    case userDetails
    case entitlements
    case keyImportExport

    var routeId: String {
        switch self {
        case .sudo(let sudo):
            return "sudo-\(sudo.id)"
        case .createSudo:
            return "createSudo"
        case .userDetails:
            return "userDetails"
        case .entitlements:
            return "entitlements"
        case .keyImportExport:
            return "keyImportExport"
        }
    }
}

/// The main screen once signed in, listing the user's Sudos, which email addresses belong to, and their account.
struct HomeView: View {

    // MARK: - Properties

    /// Called once the user has signed out or deregistered.
    let onSignedOut: () -> Void

    @State private var viewModel = HomeViewModel()

    @Environment(Router.self) private var router

    /// How the user signed in, which determines whether they deregister or sign out.
    @AppStorage(AuthenticationStrategy.storageKey) private var strategy: AuthenticationStrategy = .test

    // MARK: - View

    var body: some View {
        List {
            sudosSection
            accountSection
        }
        .overlay {
            if viewModel.isLoading {
                ProgressView()
            }
        }
        .navigationTitle("Email Home")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if viewModel.isLoadingSudos && !viewModel.isRefreshingSudos {
                    ProgressView()
                } else {
                    Button("Refresh", systemImage: "arrow.clockwise") {
                        Task {
                            await viewModel.didTapRefresh()
                        }
                    }
                    .disabled(viewModel.isLoading)
                }
            }
        }
        .task {
            await viewModel.didAppear()
        }
        .refreshable {
            await viewModel.didPullToRefresh()
        }
        .navigationDestination(for: HomeRoute.self, destination: destination)
        .onChange(of: viewModel.isSignedOut) { _, isSignedOut in
            guard isSignedOut else { return }
            onSignedOut()
        }
        .deleteSudoConfirmation(isPresented: $viewModel.showDeleteSudoConfirmation) {
            Task {
                await viewModel.didConfirmDeleteSudo()
            }
        }
        .alert("Deregister", isPresented: $viewModel.showDeregisterConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Deregister", role: .destructive) {
                Task {
                    await viewModel.didConfirmDeregister()
                }
            }
        } message: {
            Text("Are you sure you want to deregister? All Sudos, email addresses and associated data will be deleted.")
        }
        .alert("Sign Out and Remove Data?", isPresented: $viewModel.showRemoveDataConfirmation) {
            Button("Export Keys First") {
                router.push(HomeRoute.keyImportExport)
            }
            Button("Sign Out and Remove Data", role: .destructive) {
                Task {
                    await viewModel.didConfirmSignOutAndRemoveData()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "This deletes your keys from this device. Without a key backup, you won't be able to read your Sudos and email "
                    + "when you sign in again, here or on another device."
            )
        }
        .alert("Key Backup Needs Federated Sign In", isPresented: $viewModel.showTestKeyBackupInfo) {
            Button("OK") {}
        } message: {
            Text(
                "A TEST registration is tied to this device, so another device that signs in with a TEST key becomes a different "
                    + "user and can't see these Sudos. Sign in with Federated Sign In to back up your keys."
            )
        }
        .alert("An error occurred", isPresented: $viewModel.showError) {
            Button("OK") {}
        } message: {
            Text(viewModel.errorMessage)
        }
    }

    // MARK: - Subviews

    private var sudosSection: some View {
        Section {
            if viewModel.showsEmailKeyBackupNotice {
                Label {
                    Text(
                        "This device created a new key for your email. Export a key backup from Import/Export Keys below, so your "
                            + "email can be read on your other devices or after reinstalling."
                    )
                } icon: {
                    Image(systemName: "key")
                        .foregroundStyle(.blue)
                }
            }
            if viewModel.sudosNeedKeyImport {
                Label {
                    Text(
                        "Your Sudos were created on another device or before this device's data was removed, so it doesn't have the "
                            + "keys to read them. Import your keys from Import/Export Keys below. Creating a Sudo is unavailable until "
                            + "then, so new email addresses aren't sealed to keys your other devices don't have."
                    )
                } icon: {
                    Image(systemName: "key.slash")
                        .foregroundStyle(.orange)
                }
            }
            ForEach(viewModel.sudos, id: \.id) { sudo in
                NavigationLink(sudo.label ?? "New Sudo", value: HomeRoute.sudo(sudo))
            }
            .onDelete(perform: viewModel.didSwipeToDeleteSudos)
            NavigationLink(value: HomeRoute.createSudo) {
                Label("Create Sudo", systemImage: "plus")
            }
            // Existing Sudos this device can't read mean keys need importing first. With no Sudos at all there is nothing to
            // import, so this stays enabled for a new user.
            .disabled(viewModel.sudosNeedKeyImport)
        } header: {
            Text("Sudos")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text("Email addresses must belong to a Sudo. A Sudo is a digital identity created and owned by a real person.")
                if let url = URL(string: "https://docs.sudoplatform.com/guides/sudos") {
                    // A link in a footer doesn't pick up the footer's font, so it would be larger than the text above it.
                    Link("Learn more", destination: url)
                        .font(.footnote)
                }
            }
        }
        .disabled(viewModel.isLoadingSudos)
    }

    private var accountSection: some View {
        Section {
            NavigationLink(value: HomeRoute.userDetails) {
                LabeledContent("Signed in with", value: strategy.description)
            }
            NavigationLink("Entitlements", value: HomeRoute.entitlements)
            switch strategy {
            case .test:
                // Looks like the Federated Sign In row, but explains why key backup isn't available instead of opening it.
                Button(action: viewModel.didTapKeyImportExportWithTestKeys) {
                    HStack {
                        Text("Import/Export Keys")
                        Spacer()
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .foregroundStyle(.primary)
                Button("Deregister", role: .destructive, action: viewModel.didTapDeregister)
            case .fsso:
                NavigationLink("Import/Export Keys", value: HomeRoute.keyImportExport)
                Button("Sign Out") {
                    Task {
                        await viewModel.didTapSignOut()
                    }
                }
                Button("Sign Out and Remove Data", role: .destructive, action: viewModel.didTapSignOutAndRemoveData)
            }
        } header: {
            Text("Account")
        } footer: {
            if strategy == .fsso {
                Text(
                    "Sign Out keeps your keys on this device, so you can read your Sudos and email when you sign back in. "
                        + "Sign Out and Remove Data deletes them."
                )
            }
        }
        .disabled(viewModel.isLoading)
    }

    // MARK: - Navigation

    @ViewBuilder
    private func destination(for route: HomeRoute) -> some View {
        switch route {
        case .sudo(let sudo):
            // The latest version, in case it has been edited since it was pushed.
            SudoDetailView(
                sudo: viewModel.sudo(withId: sudo.id) ?? sudo,
                onUpdated: viewModel.didUpdateSudo,
                onDeleted: viewModel.didDeleteSudo
            )
        case .createSudo:
            CreateSudoView { createdSudo in
                viewModel.didCreateSudo(createdSudo)
                router.pop()
            }
        case .userDetails:
            UserDetailsView()
        case .entitlements:
            EntitlementsView()
        case .keyImportExport:
            KeyImportExportView {
                Task {
                    await viewModel.didImportKeys()
                }
            }
        }
    }
}

extension View {

    /// Asks the user to confirm deleting a Sudo, warning that its email addresses will be lost.
    func deleteSudoConfirmation(isPresented: Binding<Bool>, onConfirm: @escaping () -> Void) -> some View {
        alert("Delete Sudo", isPresented: isPresented) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive, action: onConfirm)
        } message: {
            Text("Deleting this Sudo will also delete its email addresses, along with all of their email. This cannot be undone.")
        }
    }
}
