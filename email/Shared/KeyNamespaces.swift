//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

/// Key namespaces shared by the app and its notification extension.
///
/// The app and the extension must use the same namespace, or the extension can't read the app's keys to decrypt
/// notifications. Key backups only import on another platform if it uses the same namespace too, so an app that overrides
/// the SDK default should use its value on every platform it exchanges backups with.
enum KeyNamespaces {

    /// The namespace the email SDK stores email address and alias keys under. Every email example app, on every platform,
    /// uses this namespace so their key backups import into each other. It differs from the SDK's default, `"sudo-email"`, to
    /// show the namespace can be overridden and owned by the application.
    static let email = "sudo-email-example"

    /// The namespace of the key manager TEST registration loads the bundled registration key into to sign the request. Kept
    /// apart from the email namespace so that key never ends up in an email key backup. Nothing persistent depends on it:
    /// the key is loaded from the bundle at each registration.
    static let registration = "registration"
}
