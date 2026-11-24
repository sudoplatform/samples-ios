//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import Observation
import SwiftUI

/// The app's navigation stack. Screens push their own routes and declare where those routes go with
/// `navigationDestination(for:)`, so a screen can handle what comes back from the screens it opens.
@Observable
@MainActor
final class Router {

    // MARK: - Properties

    /// The screens pushed above Home.
    var path = NavigationPath()

    // MARK: - Methods

    /// Pushes a screen.
    func push<Route: Hashable>(_ route: Route) {
        path.append(route)
    }

    /// Goes back one screen.
    func pop() {
        guard !path.isEmpty else { return }
        path.removeLast()
    }

    /// Goes back to the screen at `depth`, the number of screens above Home it was shown at.
    func pop(toDepth depth: Int) {
        let screensAbove = path.count - depth
        guard screensAbove >= 1 else { return }
        path.removeLast(screensAbove)
    }

    /// Goes back to Home.
    func popToRoot() {
        path = NavigationPath()
    }
}

/// A route that's equal to another, and hashes, by an identifier, so routes can carry SDK types that aren't `Hashable`.
protocol IdentifiedRoute: Hashable {
    /// Identifies the route, including any values it carries.
    var routeId: String { get }
}

extension IdentifiedRoute {

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.routeId == rhs.routeId
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(routeId)
    }
}

extension View {

    /// Records the navigation depth this screen was first shown at, so it can later go back to itself, e.g. past several screens
    /// it opened.
    func recordingNavigationDepth(_ depth: Binding<Int?>, in router: Router) -> some View {
        onAppear {
            if depth.wrappedValue == nil {
                depth.wrappedValue = router.path.count
            }
        }
    }
}
