//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import SudoEmail
import SwiftUI

/// A form to create a custom email folder, or rename one.
struct CustomFolderView: View {

    // MARK: - Properties

    /// Called with the folder's name once saved. The caller closes this screen, as it's hosted in a UIKit navigation stack.
    let onSaved: (String) -> Void

    @State private var viewModel: CustomFolderViewModel

    // MARK: - Lifecycle

    /// - Parameters:
    ///   - mode: Whether to create a folder or rename one.
    ///   - emailAddress: The email address the folder belongs to.
    ///   - name: The folder's current name, when renaming.
    ///   - onSaved: Called with the folder's name once saved.
    init(mode: CustomFolderViewModel.Mode, emailAddress: EmailAddress, name: String = "", onSaved: @escaping (String) -> Void) {
        self.onSaved = onSaved
        _viewModel = State(initialValue: CustomFolderViewModel(mode: mode, emailAddress: emailAddress, name: name))
    }

    // MARK: - View

    var body: some View {
        Form {
            Section {
                TextField("Enter the name for the custom folder", text: $viewModel.name)
                    .submitLabel(.done)
            } header: {
                Text("Custom Folder Name")
            } footer: {
                Text("Custom folders belong to \(viewModel.emailAddress.emailAddress).")
            }
            .disabled(viewModel.isLoading)
        }
        .navigationTitle(viewModel.title)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if viewModel.isLoading {
                    ProgressView()
                } else {
                    Button(viewModel.saveLabel) {
                        Task {
                            await viewModel.didTapSave()
                        }
                    }
                    .disabled(!viewModel.isSaveEnabled)
                }
            }
        }
        .onChange(of: viewModel.savedFolderName) { _, savedFolderName in
            guard let savedFolderName else { return }
            onSaved(savedFolderName)
        }
        .alert("An error occurred", isPresented: $viewModel.showError) {
            Button("OK") {}
        } message: {
            Text(viewModel.errorMessage)
        }
    }
}
