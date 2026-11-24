//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import SudoEmail
@preconcurrency import SudoProfiles
import SwiftUI

/// A form to provision an email alias for a Sudo.
struct CreateEmailAliasView: View {

    // MARK: - Properties

    /// Called with the provisioned alias. The caller closes this screen, as it's hosted in a UIKit navigation stack.
    let onCreated: (EmailAlias) -> Void

    /// Called when the screen can't be used, e.g. because no alias domains could be loaded.
    let onClose: () -> Void

    @State private var viewModel: CreateEmailAliasViewModel

    // MARK: - Lifecycle

    init(sudo: Sudo, onCreated: @escaping (EmailAlias) -> Void, onClose: @escaping () -> Void) {
        self.onCreated = onCreated
        self.onClose = onClose
        _viewModel = State(initialValue: CreateEmailAliasViewModel(sudo: sudo))
    }

    // MARK: - View

    var body: some View {
        Form {
            if viewModel.externalAliasesEnabled {
                Section {
                    Picker("Forwards to", selection: $viewModel.aliasType) {
                        ForEach(CreateEmailAliasViewModel.AliasType.allCases) { aliasType in
                            Text(aliasType.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            Section {
                TextField("Enter local part of the alias address", text: $viewModel.localPart)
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
                Text("Alias Address")
            } footer: {
                availabilityFooter
            }
            Section {
                switch viewModel.aliasType {
                case .internal:
                    if viewModel.emailAddresses.isEmpty {
                        Text("This Sudo has no email addresses to forward to.")
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("Email address", selection: $viewModel.realEmailAddressId) {
                            ForEach(viewModel.emailAddresses, id: \.id) { emailAddress in
                                Text(emailAddress.emailAddress).tag(Optional(emailAddress.id))
                            }
                        }
                    }
                case .external:
                    TextField("Enter your external email address", text: $viewModel.externalAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.emailAddress)
                }
            } header: {
                Text("Forwards To")
            } footer: {
                switch viewModel.aliasType {
                case .internal:
                    Text("Email sent to the alias is delivered to one of \(viewModel.sudo.label ?? "this Sudo")'s email addresses.")
                case .external:
                    if !viewModel.trimmedExternalAddress.isEmpty, !viewModel.isExternalAddressValid {
                        Text("Invalid email format").foregroundStyle(.red)
                    } else {
                        Text("You'll need to verify the external address before the alias forwards to it.")
                    }
                }
            }
        }
        .disabled(viewModel.isLoading)
        .navigationTitle("Create Email Alias")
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
        .task(id: viewModel.aliasAddress) {
            // Check once the user stops typing. Typing again cancels this task, and so the pending check.
            guard !viewModel.trimmedLocalPart.isEmpty else { return }
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await viewModel.checkAvailability()
        }
        .onChange(of: viewModel.createdAlias?.id) { _, createdId in
            guard createdId != nil, let createdAlias = viewModel.createdAlias else { return }
            onCreated(createdAlias)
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

    /// Says whether the entered alias address is available.
    @ViewBuilder private var availabilityFooter: some View {
        if viewModel.domain.isEmpty {
            Text("Loading domains…")
        } else {
            switch viewModel.availability {
            case .unknown:
                Text(viewModel.trimmedLocalPart.isEmpty ? "The alias will be @\(viewModel.domain)." : viewModel.aliasAddress)
            case .checking:
                Label("Checking \(viewModel.aliasAddress)…", systemImage: "hourglass")
            case .available:
                Label("\(viewModel.aliasAddress) is available", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            case .unavailable:
                Label("\(viewModel.aliasAddress) isn't available", systemImage: "xmark.circle.fill")
                    .foregroundStyle(.red)
            }
        }
    }
}
