//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import Observation

/// Decides whether the app shows sign in or Home.
@Observable
@MainActor
final class AppState {

    // MARK: - Supplementary

    /// What the app is showing.
    enum Screen: Equatable {
        /// Sign in, saying so if the user is there because their session expired.
        case signIn(sessionExpired: Bool)
        /// Home, in a navigation stack.
        case home
    }

    // MARK: - Properties

    /// What the app is showing.
    private(set) var screen: Screen = .signIn(sessionExpired: false)

    /// The navigation stack shown while signed in. A new one each time the user signs in, so they start at Home.
    private(set) var router = Router()

    @ObservationIgnored private let dependencies: AppDependencies?

    // MARK: - Lifecycle

    init(dependencies: AppDependencies? = AppDelegate.dependencies) {
        self.dependencies = dependencies
    }

    // MARK: - Actions

    /// Shows Home once the user has signed in.
    func didSignIn() {
        dependencies?.session.didSignIn()
        router = Router()
        screen = .home
    }

    /// Shows sign in once the user has signed out or deregistered.
    func didSignOut() {
        screen = .signIn(sessionExpired: false)
    }

    /// Goes back to sign in, saying why, if the session expires while signed in.
    func sessionExpiryDidChange(hasExpired: Bool) {
        guard hasExpired, screen == .home else { return }
        screen = .signIn(sessionExpired: true)
    }
}
