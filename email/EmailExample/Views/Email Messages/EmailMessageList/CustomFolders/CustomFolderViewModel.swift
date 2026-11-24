//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import Foundation
import Observation
import SudoEmail
import SudoLogging

/// Creates a custom email folder, or renames one.
@Observable
@MainActor
final class CustomFolderViewModel {

    // MARK: - Supplementary

    /// Whether the form creates a folder or renames one.
    enum Mode: Equatable {
        /// Create a new custom folder.
        case create
        /// Rename the custom folder with this identifier.
        case update(folderId: String)
    }

    // MARK: - Properties

    /// Whether the form creates a folder or renames one.
    let mode: Mode

    /// The email address the folder belongs to.
    let emailAddress: EmailAddress

    /// The folder name the user has entered.
    var name: String

    /// True while the folder is being saved.
    var isLoading = false

    /// The saved folder's name, once saved.
    var savedFolderName: String?

    /// True if `errorMessage` should be presented to the user.
    var showError = false

    /// The error to present to the user.
    var errorMessage = ""

    @ObservationIgnored private let dependencies: AppDependencies

    // MARK: - Properties: Computed

    /// The screen's title.
    var title: String {
        mode == .create ? "Create Custom Folder" : "Update Custom Folder"
    }

    /// The label of the button that saves the folder.
    var saveLabel: String {
        mode == .create ? "Create" : "Update"
    }

    /// The name with surrounding whitespace removed.
    var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// True if a name has been entered and nothing is in progress.
    var isSaveEnabled: Bool {
        !trimmedName.isEmpty && !isLoading
    }

    // MARK: - Lifecycle

    /// - Parameters:
    ///   - mode: Whether to create a folder or rename one.
    ///   - emailAddress: The email address the folder belongs to.
    ///   - name: The folder's current name, when renaming.
    ///   - dependencies: The app's dependencies.
    init(mode: Mode, emailAddress: EmailAddress, name: String = "", dependencies: AppDependencies = AppDelegate.dependencies) {
        self.mode = mode
        self.emailAddress = emailAddress
        self.name = name
        self.dependencies = dependencies
    }

    // MARK: - Actions

    /// Creates or renames the folder, setting `savedFolderName` on success or presenting the error on failure.
    func didTapSave() async {
        let name = trimmedName
        isLoading = true
        defer { isLoading = false }
        do {
            switch mode {
            case .create:
                Logger.sampleLogger.info("Creating custom folder...")
                let input = CreateCustomEmailFolderInput(emailAddressId: emailAddress.id, customFolderName: name)
                _ = try await dependencies.emailClient.createCustomEmailFolder(withInput: input)
            case .update(let folderId):
                Logger.sampleLogger.info("Updating custom folder...")
                let input = UpdateCustomEmailFolderInput(
                    emailFolderId: folderId,
                    emailAddressId: emailAddress.id,
                    values: UpdateCustomEmailFolderValues(customFolderName: name)
                )
                _ = try await dependencies.emailClient.updateCustomEmailFolder(withInput: input)
            }
            savedFolderName = name
        } catch {
            Logger.sampleLogger.error("Failed to save custom folder: \(error)")
            guard await !dependencies.session.didExpire(after: error) else { return }
            errorMessage = error.localizedDescription
            showError = true
        }
    }
}
