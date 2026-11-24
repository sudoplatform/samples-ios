//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import Foundation
import Observation
import SudoEmail
import SudoLogging
@preconcurrency import SudoProfiles
import UIKit

/// Shows a Sudo's email addresses and email aliases, and manages them: deleting addresses, enabling, disabling, verifying and
/// deleting aliases, and deleting the Sudo itself.
@Observable
@MainActor
final class SudoDetailViewModel {

    // MARK: - Supplementary

    /// The most email addresses listed at once.
    static let emailAddressListLimit = 30

    /// What can be done to an alias by swiping it.
    enum AliasAction: String, CaseIterable, Identifiable {
        case verify = "Verify"
        case enable = "Enable"
        case disable = "Disable"
        case delete = "Delete"

        var id: Self { self }
    }

    // MARK: - Properties

    /// The Sudo being shown.
    private(set) var sudo: Sudo

    /// The Sudo's email addresses.
    private(set) var emailAddresses: [EmailAddress] = []

    /// The Sudo's email aliases.
    private(set) var emailAliases: [EmailAlias] = []

    /// Whether email aliases are enabled for this account.
    private(set) var aliasesEnabled = true

    /// True until the email addresses have loaded once, so the section shows a loading row instead.
    private(set) var isLoadingEmailAddresses = true

    /// True until the email aliases have loaded once, so the section shows a loading row instead.
    private(set) var isLoadingEmailAliases = true

    /// True while something is being deleted, enabled, disabled or verified.
    var isLoading = false

    /// True once the Sudo has been deleted, so the screen should close.
    private(set) var isDeleted = false

    /// True if the delete Sudo confirmation should be presented.
    var showDeleteConfirmation = false

    /// The email address the user has swiped to delete, awaiting confirmation.
    var emailAddressPendingDeletion: EmailAddress?

    /// The alias a verification code has been sent for, awaiting the code.
    var aliasPendingVerification: EmailAlias?

    /// The verification code the user has entered.
    var verificationCode = ""

    /// True if `alertMessage` should be presented to the user.
    var showAlert = false

    /// The title of the alert to present.
    var alertTitle = ""

    /// The message to present to the user.
    var alertMessage = ""

    /// A short confirmation shown briefly, e.g. after copying an address.
    var toastMessage: String?

    @ObservationIgnored private let dependencies: AppDependencies

    // MARK: - Properties: Computed

    /// True if the entered verification code looks valid.
    var isVerificationCodeValid: Bool {
        VerificationCodeValidation.isValid(verificationCode)
    }

    // MARK: - Lifecycle

    init(sudo: Sudo, dependencies: AppDependencies = AppDelegate.dependencies) {
        self.sudo = sudo
        self.dependencies = dependencies
    }

    // MARK: - Actions

    /// Loads the email addresses and aliases, picking up any created or changed on the screens this one opens.
    func didAppear() async {
        async let addresses: Void = loadEmailAddresses()
        async let aliases: Void = loadEmailAliases()
        _ = await (addresses, aliases)
    }

    /// Replaces the Sudo once its label has been edited.
    func didUpdateSudo(_ updatedSudo: Sudo) {
        sudo = updatedSudo
    }

    /// Copies an email address or alias address to the clipboard.
    func didTapCopy(_ address: String) {
        UIPasteboard.general.string = address
        toastMessage = "\(address) copied"
    }

    func didTapDelete() {
        showDeleteConfirmation = true
    }

    /// Deletes the Sudo, along with its email addresses.
    func didConfirmDelete() async {
        Logger.sampleLogger.info("Deleting Sudo...")
        isLoading = true
        defer { isLoading = false }
        do {
            try await dependencies.profilesClient.deleteSudo(input: SudoDeleteInput(sudoId: sudo.id, version: sudo.version))
            isDeleted = true
        } catch {
            Logger.sampleLogger.error("Failed to delete Sudo: \(error)")
            await present(error, doing: "delete the Sudo")
        }
    }

    /// Asks for confirmation before deleting an email address, as its email will be lost.
    func didSwipeToDelete(_ emailAddress: EmailAddress) {
        emailAddressPendingDeletion = emailAddress
    }

    /// Deletes the email address the user swiped.
    func didConfirmDeleteEmailAddress() async {
        guard let emailAddress = emailAddressPendingDeletion else { return }
        emailAddressPendingDeletion = nil
        isLoading = true
        defer { isLoading = false }
        do {
            _ = try await dependencies.emailClient.deprovisionEmailAddress(emailAddress.id)
            emailAddresses.removeAll { $0.id == emailAddress.id }
        } catch let error as KeyPairRemovalFailedError {
            // The address was deleted, but its key couldn't be removed from this device.
            Logger.sampleLogger.error("Deleted email address, but failed to remove its keys: \(error)")
            emailAddresses.removeAll { $0.id == emailAddress.id }
            present(
                title: "Email Address Deleted",
                message: "\(emailAddress.emailAddress) was deleted, but its key couldn't be removed from this device."
            )
        } catch {
            Logger.sampleLogger.error("Failed to delete email address: \(error)")
            await present(error, doing: "delete the email address")
        }
    }

    /// The swipe actions for an alias, which depend on whether it forwards to an internal or external address, and its status.
    func actions(for alias: EmailAlias) -> [AliasAction] {
        switch alias.realAddressType {
        case .external:
            return SwipeActionResolver.actions(for: alias).compactMap(AliasAction.init(rawValue:))
        case .internal:
            return [.delete, alias.status == .enabled ? .disable : .enable]
        }
    }

    /// True if tapping the alias should verify its external address, rather than open it for editing.
    func needsVerification(_ alias: EmailAlias) -> Bool {
        alias.realAddressType == .external && alias.status == .pending
    }

    /// Performs a swipe action on an alias.
    func perform(_ action: AliasAction, on alias: EmailAlias) async {
        switch action {
        case .verify:
            await startVerification(of: alias)
        case .enable:
            await update(alias, doing: "enable the alias") {
                try await self.dependencies.emailClient.enableEmailAlias(withInput: EnableEmailAliasInput(emailAliasId: alias.id))
            }
        case .disable:
            await update(alias, doing: "disable the alias") {
                try await self.dependencies.emailClient.disableEmailAlias(withInput: DisableEmailAliasInput(emailAliasId: alias.id))
            }
        case .delete:
            isLoading = true
            defer { isLoading = false }
            do {
                _ = try await dependencies.emailClient.deprovisionEmailAlias(withInput: DeprovisionEmailAliasInput(emailAliasId: alias.id))
                emailAliases.removeAll { $0.id == alias.id }
            } catch {
                Logger.sampleLogger.error("Failed to delete email alias: \(error)")
                await present(error, doing: "delete the alias")
            }
        }
    }

    /// Sends a verification code to an external alias's address, then asks for it.
    func startVerification(of alias: EmailAlias) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let input = VerifyExternalEmailAddressInput(emailAddress: alias.realAddress, emailAliasId: alias.id, verificationCode: nil)
            _ = try await dependencies.emailClient.verifyExternalEmailAddress(withInput: input)
            verificationCode = ""
            aliasPendingVerification = alias
        } catch {
            Logger.sampleLogger.error("Failed to send verification code: \(error)")
            await present(error, doing: "send a verification code")
        }
    }

    /// Verifies the alias with the code the user entered.
    func didSubmitVerificationCode() async {
        guard let alias = aliasPendingVerification else { return }
        aliasPendingVerification = nil
        isLoading = true
        defer { isLoading = false }
        do {
            let input = VerifyExternalEmailAddressInput(emailAddress: alias.realAddress, emailAliasId: alias.id, verificationCode: verificationCode)
            let result = try await dependencies.emailClient.verifyExternalEmailAddress(withInput: input)
            if result.isVerified {
                present(title: "Verified", message: "\(alias.aliasAddress) now forwards to \(alias.realAddress).")
                await loadEmailAliases()
            } else {
                present(title: "Verification Failed", message: result.reason ?? "The code wasn't accepted.")
            }
        } catch {
            Logger.sampleLogger.error("Failed to verify alias: \(error)")
            await present(error, doing: "verify the alias")
        }
    }

    // MARK: - Helpers

    private func loadEmailAddresses() async {
        defer { isLoadingEmailAddresses = false }
        do {
            let output = try await dependencies.emailClient.listEmailAddresses(
                withInput: ListEmailAddressesInput(limit: Self.emailAddressListLimit, nextToken: nil)
            )
            emailAddresses = output.items.filter { address in address.owners.contains { $0.id == sudo.id } }
        } catch {
            Logger.sampleLogger.error("Failed to list email addresses: \(error)")
            await present(error, doing: "list email addresses")
        }
    }

    /// Checks whether aliases are enabled, then loads the Sudo's aliases.
    func loadEmailAliases() async {
        defer { isLoadingEmailAliases = false }
        do {
            aliasesEnabled = try await dependencies.emailClient.getConfigurationData().emailAliasesEnabled
            guard aliasesEnabled else {
                emailAliases = []
                return
            }
            let output = try await dependencies.emailClient.listEmailAliasesForOwner(withInput: ListEmailAliasesForOwnerInput())
            emailAliases = output.items.filter { alias in alias.owners.contains { $0.id == sudo.id } }
        } catch {
            Logger.sampleLogger.error("Failed to list email aliases: \(error)")
            await present(error, doing: "list email aliases")
        }
    }

    private func update(_ alias: EmailAlias, doing operation: String, _ change: () async throws -> EmailAlias) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let updatedAlias = try await change()
            if let index = emailAliases.firstIndex(where: { $0.id == alias.id }) {
                emailAliases[index] = updatedAlias
            }
        } catch {
            Logger.sampleLogger.error("Failed to \(operation): \(error)")
            await present(error, doing: operation)
        }
    }

    /// Shows an error, unless it means the session has expired, in which case the app goes back to sign in instead.
    private func present(_ error: Error, doing operation: String) async {
        guard await !dependencies.session.didExpire(after: error) else { return }
        present(title: "An error occurred", message: "Failed to \(operation): \(error.localizedDescription)")
    }

    private func present(title: String, message: String) {
        alertTitle = title
        alertMessage = message
        showAlert = true
    }
}
