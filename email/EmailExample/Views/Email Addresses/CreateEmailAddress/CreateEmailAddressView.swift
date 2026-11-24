//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import SudoEmail
@preconcurrency import SudoProfiles
import SwiftUI

/// A form to provision an email address for a Sudo.
struct CreateEmailAddressView: View {

    // MARK: - Properties

    /// Called with the provisioned email address. The caller closes this screen, as it's hosted in a UIKit navigation stack.
    let onCreated: (EmailAddress) -> Void

    /// Called when the screen can't be used, e.g. because no domains could be loaded.
    let onClose: () -> Void

    @State private var viewModel: CreateEmailAddressViewModel

    // MARK: - Lifecycle

    init(sudo: Sudo, onCreated: @escaping (EmailAddress) -> Void, onClose: @escaping () -> Void) {
        self.onCreated = onCreated
        self.onClose = onClose
        _viewModel = State(initialValue: CreateEmailAddressViewModel(sudo: sudo))
    }

    // MARK: - View

    var body: some View {
        Form {
            Section {
                TextField("Enter local part of the email address", text: $viewModel.localPart)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.emailAddress)
                if viewModel.domains.count > 1 {
                    Picker("Domain", selection: $viewModel.domain) {
                        ForEach(viewModel.domains, id: \.self) { domain in
                            Text(domain)
                        }
                    }
                }
            } header: {
                Text("Email Address")
            } footer: {
                availabilityFooter
            }
            Section {
                TextField("Enter display name (Optional)", text: $viewModel.displayName)
            } header: {
                Text("Display Name")
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    Text("The email address will belong to \(viewModel.sudo.label ?? "this Sudo").")
                    Text(
                        "Addresses from different configured domains can be provisioned and used to communicate with other recipients. "
                            + "Entering the local part of the email address above checks it's available on the chosen domain."
                    )
                    Link("Learn more", destination: URL(string: "https://docs.sudoplatform.com/guides/email/manage-email-addresses")!)
                }
            }
        }
        .disabled(viewModel.isLoading)
        .navigationTitle("Create Email Address")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if viewModel.isLoading {
                    ProgressView()
                } else {
                    Button("Create") {
                        Task {
                            await viewModel.didTapCreate()
                        }
                    }
                    .disabled(!viewModel.isCreateEnabled)
                }
            }
        }
        .task {
            await viewModel.didAppear()
        }
        .task(id: viewModel.address) {
            // Check once the user stops typing. Typing again cancels this task, and so the pending check.
            guard viewModel.isLocalPartValid else { return }
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await viewModel.checkAvailability()
        }
        .onChange(of: viewModel.createdEmailAddress?.id) { _, createdId in
            guard createdId != nil, let createdEmailAddress = viewModel.createdEmailAddress else { return }
            onCreated(createdEmailAddress)
        }
        .alert("An error occurred", isPresented: $viewModel.showError) {
            Button("OK") {
                if viewModel.shouldClose {
                    onClose()
                }
            }
        } message: {
            Text(viewModel.errorMessage)
        }
    }

    // MARK: - Subviews

    /// Says whether the entered address is available.
    @ViewBuilder private var availabilityFooter: some View {
        if viewModel.domain.isEmpty {
            Text("Loading domains…")
        } else {
            switch viewModel.availability {
            case .unknown:
                Text(viewModel.isLocalPartValid ? viewModel.address : "Enter at least 3 characters.")
            case .checking:
                Label("Checking \(viewModel.address)…", systemImage: "hourglass")
            case .available:
                Label("\(viewModel.address) is available", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            case .unavailable:
                Label("\(viewModel.address) isn't available", systemImage: "xmark.circle.fill")
                    .foregroundStyle(.red)
            }
        }
    }
}
