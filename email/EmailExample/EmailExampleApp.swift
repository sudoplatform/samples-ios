//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import SwiftUI

@main
struct EmailExampleApp: App {

    /// Sets up the Sudo Platform clients at launch, and handles push notification registration.
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup {
            // Unit tests set up their own dependencies, so the app shows nothing while they run.
            if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
                RootView()
            } else {
                Color.clear
            }
        }
    }
}

/// Shows sign in, or Home in a navigation stack once the user is signed in.
struct RootView: View {

    @State private var appState = AppState()

    var body: some View {
        Group {
            switch appState.screen {
            case .signIn(let sessionExpired):
                AuthenticationView(isSessionExpired: sessionExpired) {
                    appState.didSignIn()
                }
            case .home:
                @Bindable var router = appState.router
                NavigationStack(path: $router.path) {
                    HomeView {
                        appState.didSignOut()
                    }
                    // Small titles throughout: screens pushed onto this stack inherit the display mode.
                    .navigationBarTitleDisplayMode(.inline)
                }
                .environment(router)
            }
        }
        // Any screen can find the session has expired; go back to sign in from wherever the user is.
        .onChange(of: AppDelegate.dependencies.session.hasExpired) { _, hasExpired in
            appState.sessionExpiryDidChange(hasExpired: hasExpired)
        }
    }
}
