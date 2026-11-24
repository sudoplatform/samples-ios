//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import SudoEmail
import SwiftUI

/// Settings for one email address: whether it sends notifications.
struct EmailAddressSettingsView: View {

    // MARK: - Properties

    @State private var viewModel: EmailAddressSettingsViewModel

    // MARK: - Lifecycle

    init(emailAddress: EmailAddress) {
        _viewModel = State(initialValue: EmailAddressSettingsViewModel(emailAddress: emailAddress))
    }

    // MARK: - View

    var body: some View {
        Form {
            Section {
                Toggle(
                    "Notifications",
                    isOn: Binding(
                        get: { viewModel.notificationsEnabled },
                        set: { enabled in
                            Task {
                                await viewModel.didChangeNotificationsEnabled(enabled)
                            }
                        }
                    )
                )
                .disabled(!viewModel.isNotificationsAvailable || viewModel.isLoading)
            } header: {
                Text(viewModel.emailAddress.emailAddress)
            } footer: {
                if viewModel.isNotificationsAvailable {
                    Text("Notifies this device when the email address receives an email.")
                } else {
                    Text("Notifications aren't available in this environment.")
                }
            }
        }
        .navigationTitle("Settings")
        .alert("An error occurred", isPresented: $viewModel.showError) {
            Button("OK") {}
        } message: {
            Text(viewModel.errorMessage)
        }
    }
}
