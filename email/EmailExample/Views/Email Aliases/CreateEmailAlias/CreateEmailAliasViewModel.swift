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

/// Provisions an email alias for a Sudo, forwarding either to one of the Sudo's email addresses or, where the
/// environment allows it, to an external address.
@Observable
@MainActor
final class CreateEmailAliasViewModel {

    // MARK: - Supplementary

    /// Where the alias forwards to.
    enum AliasType: String, CaseIterable, Identifiable {
        /// One of the Sudo's email addresses.
        case `internal` = "Internal"
        /// An address outside the platform, which must be verified before the alias forwards to it.
        case external = "External"

        var id: Self { self }
    }

    /// Whether the entered alias address can be provisioned.
    enum Availability: Equatable {
        /// Not checked yet.
        case unknown
        /// Being checked with the email service.
        case checking
        /// Available to provision.
        case available
        /// Taken, or not allowed.
        case unavailable
    }

    // MARK: - Properties

    /// The Sudo the alias will belong to.
    let sudo: Sudo

    /// The alias domains, loaded by `didAppear()`.
    private(set) var domains: [String] = []

    /// The domain to provision the alias on.
    var domain = "" {
        didSet { availability = .unknown }
    }

    /// The Sudo's email addresses, which an internal alias can forward to.
    private(set) var emailAddresses: [EmailAddress] = []

    /// True if this environment allows aliases that forward to external addresses.
    private(set) var externalAliasesEnabled = false

    /// Where the alias forwards to.
    var aliasType: AliasType = .internal

    /// The part of the alias address before the `@`.
    var localPart = "" {
        didSet { availability = .unknown }
    }

    /// The identifier of the Sudo's email address an internal alias forwards to.
    var realEmailAddressId: String?

    /// The external address an external alias forwards to.
    var externalAddress = ""

    /// Whether the entered alias address can be provisioned.
    private(set) var availability: Availability = .unknown

    /// True while the form loads or the alias is being provisioned.
    var isLoading = false

    /// True once the form has loaded.
    private(set) var hasLoaded = false

    /// The alias once provisioned.
    var createdAlias: EmailAlias?

    /// True if `errorMessage` should be presented to the user.
    var showError = false

    /// The error to present to the user.
    var errorMessage = ""

    /// True if the screen can't be used, so it should close once the error is dismissed.
    var shouldClose = false

    @ObservationIgnored private let dependencies: AppDependencies

    // MARK: - Properties: Computed

    /// The local part with surrounding whitespace removed.
    var trimmedLocalPart: String {
        localPart.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The alias address that will be provisioned.
    var aliasAddress: String {
        "\(trimmedLocalPart)@\(domain)"
    }

    /// The external address with surrounding whitespace removed.
    var trimmedExternalAddress: String {
        externalAddress.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// True if the external address looks like an email address.
    var isExternalAddressValid: Bool {
        EmailValidation.isValidFormat(trimmedExternalAddress)
    }

    /// The address the alias forwards to, if one has been chosen or entered.
    var realAddress: String? {
        switch aliasType {
        case .internal:
            return emailAddresses.first { $0.id == realEmailAddressId }?.emailAddress
        case .external:
            return isExternalAddressValid ? trimmedExternalAddress : nil
        }
    }

    /// True if the alias address is available, a forwarding address is set and nothing is in progress.
    var isCreateEnabled: Bool {
        availability == .available && realAddress != nil && !isLoading
    }

    // MARK: - Lifecycle

    init(sudo: Sudo, dependencies: AppDependencies = AppDelegate.dependencies) {
        self.sudo = sudo
        self.dependencies = dependencies
    }

    // MARK: - Actions

    /// Loads the alias domains, the Sudo's email addresses and whether external aliases are allowed.
    func didAppear() async {
        guard !hasLoaded else { return }
        isLoading = true
        defer { isLoading = false }
        let emailClient = dependencies.emailClient
        // External aliases are optional, so if the configuration can't be read, offer internal aliases only.
        externalAliasesEnabled = (try? await emailClient.getConfigurationData().externalEmailAliasesEnabled) ?? false
        do {
            domains = try await emailClient.listEmailDomains().filter(\.isAliasDomain).map(\.domain)
            guard let first = domains.first else {
                present(error: "No alias domains are available to provision on.", close: true)
                return
            }
            domain = first
            let output = try await emailClient.listEmailAddresses(withInput: ListEmailAddressesInput(limit: 50, nextToken: nil))
            emailAddresses = output.items.filter { address in address.owners.contains { $0.id == sudo.id } }
            realEmailAddressId = emailAddresses.first?.id
            hasLoaded = true
        } catch {
            Logger.sampleLogger.error("Failed to load the create alias form: \(error)")
            guard await !dependencies.session.didExpire(after: error) else { return }
            present(error: "Failed to load the form: \(error.localizedDescription)", close: true)
        }
    }

    /// Checks whether the entered alias address is available. The view calls this once the user stops typing.
    func checkAvailability() async {
        guard !trimmedLocalPart.isEmpty, !domain.isEmpty else {
            availability = .unknown
            return
        }
        let checkedAddress = aliasAddress
        availability = .checking
        do {
            let input = CheckEmailAddressAvailabilityInput(localParts: [trimmedLocalPart], domains: [domain])
            let availableAddresses = try await dependencies.emailClient.checkEmailAddressAvailability(withInput: input)
            // Ignore the result if the user changed the address while it was being checked.
            guard checkedAddress == aliasAddress else { return }
            availability = availableAddresses.isEmpty ? .unavailable : .available
        } catch {
            Logger.sampleLogger.error("Failed to check alias availability: \(error)")
            guard checkedAddress == aliasAddress else { return }
            availability = .unknown
            guard await !dependencies.session.didExpire(after: error) else { return }
            present(error: "Failed to check alias availability: \(error.localizedDescription)")
        }
    }

    /// Provisions the alias, setting `createdAlias` on success or presenting the error on failure.
    func didTapCreate() async {
        guard let realAddress else { return }
        Logger.sampleLogger.info("Provisioning \(aliasType.rawValue.lowercased()) email alias...")
        isLoading = true
        defer { isLoading = false }
        do {
            let ownershipProofToken = try await dependencies.profilesClient.getOwnershipProof(
                sudoId: sudo.id,
                audience: "sudoplatform.email.email-address"
            )
            let input = ProvisionEmailAliasInput(
                aliasAddress: aliasAddress,
                realAddress: realAddress,
                ownershipProofToken: ownershipProofToken
            )
            createdAlias = try await dependencies.emailClient.provisionEmailAlias(withInput: input)
        } catch {
            Logger.sampleLogger.error("Failed to provision email alias: \(error)")
            guard await !dependencies.session.didExpire(after: error) else { return }
            present(error: "Failed to create email alias: \(error.localizedDescription)")
        }
    }

    // MARK: - Helpers

    private func present(error message: String, close: Bool = false) {
        errorMessage = message
        shouldClose = close
        showError = true
    }
}
