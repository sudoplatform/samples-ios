//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import Foundation
import Observation
import SudoEmail
import SudoLogging

/// Changes an email alias's metadata and expiry date.
@Observable
@MainActor
final class UpdateEmailAliasViewModel {

    // MARK: - Properties

    /// The email alias being updated.
    let emailAlias: EmailAlias

    /// The metadata as `key: value` pairs separated by commas.
    var metadataText: String

    /// Whether the alias expires.
    var expires: Bool {
        didSet {
            // Default to tomorrow when turning on expiry for an alias that didn't have one.
            if expires, emailAlias.expiresAt == nil, !oldValue {
                expiresAt = Date().addingTimeInterval(86400)
            }
        }
    }

    /// When the alias expires, if `expires` is on.
    var expiresAt: Date

    /// True while the alias is being updated.
    var isLoading = false

    /// The updated alias, once saved.
    var updatedAlias: EmailAlias?

    /// True if `errorMessage` should be presented to the user.
    var showError = false

    /// The error to present to the user.
    var errorMessage = ""

    @ObservationIgnored private let originalMetadataText: String

    @ObservationIgnored private let dependencies: AppDependencies

    // MARK: - Properties: Computed

    /// The metadata to send, or `nil` if it hasn't changed. Clearing the text sends an empty map, which clears the
    /// alias's metadata.
    var changedMetadata: [String: String]? {
        guard metadataText != originalMetadataText else { return nil }
        guard !metadataText.trimmingCharacters(in: .whitespaces).isEmpty else { return [:] }
        let metadata = Self.parseMetadata(metadataText)
        return metadata.isEmpty ? nil : metadata
    }

    /// The expiry date to send, or `nil` if it hasn't changed. Turning off an existing expiry sends the epoch, which
    /// clears it.
    var changedExpiresAt: Date? {
        if expires {
            return expiresAt == emailAlias.expiresAt ? nil : expiresAt
        }
        return emailAlias.expiresAt == nil ? nil : Date(timeIntervalSince1970: 0)
    }

    /// True if something has changed and nothing is in progress.
    var isSaveEnabled: Bool {
        (changedMetadata != nil || changedExpiresAt != nil) && !isLoading
    }

    // MARK: - Lifecycle

    init(emailAlias: EmailAlias, dependencies: AppDependencies = AppDelegate.dependencies) {
        self.emailAlias = emailAlias
        self.dependencies = dependencies
        let metadataText = (emailAlias.metadata ?? [:])
            .sorted { $0.key < $1.key }
            .map { "\($0.key): \($0.value)" }
            .joined(separator: ", ")
        self.metadataText = metadataText
        originalMetadataText = metadataText
        expires = emailAlias.expiresAt != nil
        expiresAt = emailAlias.expiresAt ?? Date().addingTimeInterval(86400)
    }

    // MARK: - Actions

    /// Updates the alias with whatever has changed, setting `updatedAlias` on success or presenting the error on failure.
    func didTapSave() async {
        let metadata = changedMetadata
        let expiresAt = changedExpiresAt
        guard metadata != nil || expiresAt != nil else {
            errorMessage = "No changes detected"
            showError = true
            return
        }
        Logger.sampleLogger.info("Updating email alias...")
        isLoading = true
        defer { isLoading = false }
        do {
            let input = UpdateEmailAliasInput(emailAliasId: emailAlias.id, metadata: metadata, expiresAt: expiresAt)
            updatedAlias = try await dependencies.emailClient.updateEmailAlias(withInput: input)
        } catch {
            Logger.sampleLogger.error("Failed to update email alias: \(error)")
            guard await !dependencies.session.didExpire(after: error) else { return }
            errorMessage = error.localizedDescription
            showError = true
        }
    }

    // MARK: - Helpers

    /// Parses `key: value` pairs separated by commas. A value may contain colons; pairs without a key are ignored.
    /// - Parameter text: The text to parse.
    /// - Returns: The metadata.
    static func parseMetadata(_ text: String) -> [String: String] {
        var metadata: [String: String] = [:]
        for pair in text.components(separatedBy: ",") {
            let parts = pair.components(separatedBy: ":")
            guard parts.count >= 2 else { continue }
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            let value = parts.dropFirst().joined(separator: ":").trimmingCharacters(in: .whitespaces)
            if !key.isEmpty {
                metadata[key] = value
            }
        }
        return metadata
    }
}
