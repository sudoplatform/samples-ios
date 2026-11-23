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

    /// The namespace the telephony SDK stores phone number keys under. The same as the SDK's default but showing it
    /// can be overridden and owned by the application
    static let telephony = "sudo-telephony-example"
}
