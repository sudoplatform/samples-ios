//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

@preconcurrency import SudoTelephonyCommon
import SwiftUI

/// Settings for one of the user's phone numbers: whether it sends push notifications.
struct PhoneNumberSettingsView: View {

    // MARK: - Properties

    @State private var viewModel: PhoneNumberSettingsViewModel

    // MARK: - Lifecycle

    init(phoneNumber: PhoneNumber) {
        _viewModel = State(initialValue: PhoneNumberSettingsViewModel(phoneNumber: phoneNumber))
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
                Text(PhoneNumberDisplay.number(viewModel.phoneNumber.phoneNumber))
            } footer: {
                if viewModel.isNotificationsAvailable {
                    Text("Notifies this device when the number receives a message.")
                } else {
                    Text("Notifications aren't available. The environment may not support them, or this device hasn't registered yet.")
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
