//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import Foundation

/// How email addresses and aliases are keyed, chosen on the sign in screen. The choice is persisted so it survives relaunches,
/// and applies to the email client created when the user signs in.
enum EmailKeyMode {

    /// `UserDefaults` key for whether every email address and alias shares one key pair, i.e.
    /// `SudoEmailClientConfig.enforceSingletonKeyPair`.
    static let enforceSingletonKeyPairStorageKey = "com.sudoplatform.enforce-singleton-key-pair"

    /// `UserDefaults` key for whether the app may supply the key pair to provision with, i.e.
    /// `SudoEmailClientConfig.allowCallerManagedKeys`. When it may, the email client never removes key pairs on deprovision.
    static let allowCallerManagedKeysStorageKey = "com.sudoplatform.allow-caller-managed-keys"

    /// Describes the mode for display.
    static func description(enforceSingletonKeyPair: Bool) -> String {
        enforceSingletonKeyPair ? "Single key for email" : "Key per email address"
    }

    /// Describes whether key pairs are removed when an email address is deleted, for display. With a single key, none ever are.
    static func description(allowCallerManagedKeys: Bool, enforceSingletonKeyPair: Bool) -> String {
        if enforceSingletonKeyPair {
            return "Never (single key)"
        }
        return allowCallerManagedKeys ? "Caller-managed" : "Removed on deprovision"
    }
}
