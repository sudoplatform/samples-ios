//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import UIKit

extension UIApplication {

    /// The key window of the foreground scene, used to anchor the federated sign in and sign out UI. Falls back to the app
    /// delegate's window, which this app creates itself rather than through a scene manifest.
    var presentationAnchor: UIWindow {
        connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow) ?? (delegate?.window ?? nil) ?? UIWindow()
    }
}
