//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import SudoEmail
import SwiftUI

/// A form to change an email alias's metadata and expiry date.
struct UpdateEmailAliasView: View {

    // MARK: - Properties

    /// Called with the updated alias. The caller closes this screen, as it's hosted in a UIKit navigation stack.
    let onUpdated: (EmailAlias) -> Void

    @State private var viewModel: UpdateEmailAliasViewModel

    // MARK: - Lifecycle

    init(emailAlias: EmailAlias, onUpdated: @escaping (EmailAlias) -> Void) {
        self.onUpdated = onUpdated
        _viewModel = State(initialValue: UpdateEmailAliasViewModel(emailAlias: emailAlias))
    }

    // MARK: - View

    var body: some View {
        Form {
            Section {
                LabeledContent("Alias", value: viewModel.emailAlias.aliasAddress)
                LabeledContent("Forwards to", value: viewModel.emailAlias.realAddress)
            }
            Section {
                TextField("key1: value1, key2: value2", text: $viewModel.metadataText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("Metadata")
            } footer: {
                Text("Clear the text to remove the alias's metadata.")
            }
            Section {
                Toggle("Expires", isOn: $viewModel.expires)
                if viewModel.expires {
                    DatePicker("Expires at", selection: $viewModel.expiresAt, in: Date()...)
                }
            } header: {
                Text("Expiry")
            }
        }
        .disabled(viewModel.isLoading)
        .navigationTitle("Update Email Alias")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if viewModel.isLoading {
                    ProgressView()
                } else {
                    Button("Save") {
                        Task {
                            await viewModel.didTapSave()
                        }
                    }
                    .disabled(!viewModel.isSaveEnabled)
                }
            }
        }
        .onChange(of: viewModel.updatedAlias?.id) { _, updatedAliasId in
            guard updatedAliasId != nil, let updatedAlias = viewModel.updatedAlias else { return }
            onUpdated(updatedAlias)
        }
        .alert("An error occurred", isPresented: $viewModel.showError) {
            Button("OK") {}
        } message: {
            Text(viewModel.errorMessage)
        }
    }
}
