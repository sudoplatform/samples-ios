//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import SudoEmail
import SwiftUI

/// The first screen of the app, responsible for registering and signing in the user with the Sudo Platform, and choosing the
/// options the email client is created with.
struct AuthenticationView: View {

    // MARK: - Properties

    /// True if the user is here because their session expired, which the screen explains.
    var isSessionExpired = false

    /// Called once the user is signed in.
    let onSignedIn: () -> Void

    @State private var viewModel = AuthenticationViewModel()

    @AppStorage(AuthenticationStrategy.storageKey) private var strategy: AuthenticationStrategy = .test

    /// Whether every email address and alias shares one key pair. Chosen here because the email client is created with it at sign in.
    @AppStorage(EmailKeyMode.enforceSingletonKeyPairStorageKey) private var enforceSingletonKeyPair = false

    /// Whether the app may supply the key pair to provision with, so the email client never removes key pairs on deprovision.
    /// On by default, matching `SudoEmailClientConfig`.
    @AppStorage(EmailKeyMode.allowCallerManagedKeysStorageKey) private var allowCallerManagedKeys = true

    /// The email client configuration chosen on this screen.
    private var clientConfig: SudoEmailClientConfig {
        SudoEmailClientConfig(enforceSingletonKeyPair: enforceSingletonKeyPair, allowCallerManagedKeys: allowCallerManagedKeys)
    }

    // MARK: - View

    var body: some View {
        VStack {
            HStack {
                Image("sudoPlatformIcon").resizable().frame(width: 48, height: 48)
                Text("SUDO PLATFORM").font(.largeTitle).bold()
            }
            .padding(.top, 64)
            Text("Sudo Email Sample App").font(.body)
            Spacer()
            if isSessionExpired {
                Label("Your session has expired. Sign in again.", systemImage: "clock.badge.exclamationmark")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 16)
            }
            SampleButton(label: "Start", isLoading: viewModel.isLoading, minWidth: 300) {
                Task {
                    await viewModel.didTapStart(strategy: strategy, clientConfig: clientConfig)
                }
            }
            Picker("Sign In Method", selection: $strategy) {
                ForEach(AuthenticationStrategy.allCases) { option in
                    Text(option.description)
                }
            }
            .disabled(viewModel.isLoading)
            .frame(maxWidth: 300, maxHeight: 100)
            VStack(alignment: .leading, spacing: 4) {
                Toggle("Single key for all email", isOn: $enforceSingletonKeyPair)
                    .disabled(viewModel.isLoading)
                Text(
                    enforceSingletonKeyPair
                        ? "Single key is used to decrypt content across all email addresses and aliases. You should backup the key to "
                            + "avoid data loss. Refer to developer docs for more information."
                        : "Each email address and alias has its own key used to decrypt content. You should backup the keys to avoid data loss. "
                            + "Refer to developer docs for more information."
                )
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                // With a single key nothing is ever removed, and this sample never supplies its own keys, so the toggle would
                // make no difference.
                Toggle("Caller-managed keys", isOn: $allowCallerManagedKeys)
                    .disabled(viewModel.isLoading || enforceSingletonKeyPair)
                    .padding(.top, 8)
                Text(
                    enforceSingletonKeyPair
                        ? "Single key keeps every key, so this has no effect."
                        : allowCallerManagedKeys
                            ? "Keys are kept when an email address is deleted, as the app manages them."
                            : "An email address's keys are removed from the device when it's deleted, unless another address or alias "
                                + "still uses them."
                )
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: 300)
        }
        .padding(.bottom, 128)
        .task {
            await viewModel.didAppear(clientConfig: clientConfig)
        }
        .onChange(of: viewModel.isSignedIn) { _, isSignedIn in
            guard isSignedIn else { return }
            onSignedIn()
        }
        .alert("Failed to sign in", isPresented: $viewModel.showError) {
            Button("OK") {}
        } message: {
            Text(viewModel.errorMessage)
        }
    }
}
