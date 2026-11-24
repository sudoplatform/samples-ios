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

/// Provisions an email address for a Sudo, checking the address is available as the user types.
@Observable
@MainActor
final class CreateEmailAddressViewModel {

    // MARK: - Supplementary

    /// Whether the entered address can be provisioned.
    enum Availability: Equatable {
        /// Not checked yet, e.g. because the local part is too short.
        case unknown
        /// Being checked with the email service.
        case checking
        /// Available to provision.
        case available
        /// Taken, or not allowed.
        case unavailable
    }

    // MARK: - Properties

    /// The Sudo the email address will belong to.
    let sudo: Sudo

    /// The domains email addresses can be provisioned on, loaded by `didAppear()`.
    private(set) var domains: [String] = []

    /// The domain to provision on.
    var domain = "" {
        didSet { availability = .unknown }
    }

    /// The part of the address before the `@`.
    var localPart = "" {
        didSet { availability = .unknown }
    }

    /// An optional display name for the email address.
    var displayName = ""

    /// Whether the entered address can be provisioned.
    private(set) var availability: Availability = .unknown

    /// True while domains load or the address is being provisioned.
    var isLoading = false

    /// The email address once provisioned.
    var createdEmailAddress: EmailAddress?

    /// True if `errorMessage` should be presented to the user.
    var showError = false

    /// The error to present to the user.
    var errorMessage = ""

    /// True if the screen can't be used, e.g. because no domains could be loaded, so it should close once the error is
    /// dismissed.
    var shouldClose = false

    @ObservationIgnored private let dependencies: AppDependencies

    // MARK: - Properties: Computed

    /// The local part with surrounding whitespace removed.
    var trimmedLocalPart: String {
        localPart.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// True if the local part is long enough to check. The service needs at least three characters.
    var isLocalPartValid: Bool {
        trimmedLocalPart.count > 2
    }

    /// The address that will be provisioned.
    var address: String {
        "\(trimmedLocalPart)@\(domain)"
    }

    /// True if the address is available and nothing is in progress.
    var isCreateEnabled: Bool {
        availability == .available && !isLoading
    }

    // MARK: - Lifecycle

    init(sudo: Sudo, dependencies: AppDependencies = AppDelegate.dependencies) {
        self.sudo = sudo
        self.dependencies = dependencies
    }

    // MARK: - Actions

    /// Loads the domains email addresses can be provisioned on.
    func didAppear() async {
        guard domains.isEmpty else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            domains = try await dependencies.emailClient.listEmailDomains().filter { !$0.isAliasDomain }.map(\.domain)
            guard let first = domains.first else {
                present(error: "No email domains are available to provision on.", close: true)
                return
            }
            domain = first
        } catch {
            Logger.sampleLogger.error("Failed to list email domains: \(error)")
            guard await !dependencies.session.didExpire(after: error) else { return }
            present(error: "Failed to get supported domains: \(error.localizedDescription)", close: true)
        }
    }

    /// Checks whether the entered address is available. The view calls this once the user stops typing.
    func checkAvailability() async {
        guard isLocalPartValid, !domain.isEmpty else {
            availability = .unknown
            return
        }
        let checkedAddress = address
        availability = .checking
        do {
            let input = CheckEmailAddressAvailabilityInput(localParts: [trimmedLocalPart], domains: [domain])
            let availableAddresses = try await dependencies.emailClient.checkEmailAddressAvailability(withInput: input)
            // Ignore the result if the user changed the address while it was being checked.
            guard checkedAddress == address else { return }
            availability = availableAddresses.isEmpty ? .unavailable : .available
        } catch {
            Logger.sampleLogger.error("Failed to check email address availability: \(error)")
            guard checkedAddress == address else { return }
            availability = .unknown
            guard await !dependencies.session.didExpire(after: error) else { return }
            present(error: "Failed to check email address availability: \(error.localizedDescription)")
        }
    }

    /// Provisions the email address, setting `createdEmailAddress` on success or presenting the error on failure.
    func didTapCreate() async {
        Logger.sampleLogger.info("Provisioning email address...")
        isLoading = true
        defer { isLoading = false }
        do {
            let ownershipProofToken = try await dependencies.profilesClient.getOwnershipProof(
                sudo: sudo,
                audience: "sudoplatform.email.email-address"
            )
            let displayName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            let input = ProvisionEmailAddressInput(
                emailAddress: address,
                ownershipProofToken: ownershipProofToken,
                displayName: displayName.isEmpty ? nil : displayName
            )
            createdEmailAddress = try await dependencies.emailClient.provisionEmailAddress(withInput: input)
        } catch {
            Logger.sampleLogger.error("Failed to provision email address: \(error)")
            guard await !dependencies.session.didExpire(after: error) else { return }
            present(error: "Failed to create email address: \(error.localizedDescription)")
        }
    }

    // MARK: - Helpers

    private func present(error message: String, close: Bool = false) {
        errorMessage = message
        shouldClose = close
        showError = true
    }
}
