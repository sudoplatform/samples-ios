//
// Copyright © 2024 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

@testable import EmailExample
import SudoUser
import Foundation

import UIKit

class AuthenticatorMockSpy: Authenticator, @unchecked Sendable {

    static var defaultError: Error {
        return NSError(domain: "unit-test", code: 0, userInfo: nil) as Error
    }

    var registerCalled = false
    var registerFail = false
    var registerError = defaultError
    func register() async throws {
        registerCalled = true
        if registerFail {
            throw registerError
        }
    }

    var deregisterCalled = false
    var deregisterFail = false
    var deregisterError = defaultError
    func deregister() async throws {
        deregisterCalled = true
        if deregisterFail {
            throw deregisterError
        }
    }

    var resetCalled = false
    func reset() throws {
        resetCalled = true
    }

    var isRegisteredResult = false
    func isRegistered() async throws -> Bool {
        isRegisteredResult
    }

    var isSignedInResult = false
    func isSignedIn() async throws -> Bool {
        isSignedInResult
    }

    var signInWithKeyCalled = false
    func signInWithKey() async throws {
        signInWithKeyCalled = true
    }

    var federatedSignInCalled = false
    func federatedSignIn(presentationAnchor: UIWindow) async throws {
        federatedSignInCalled = true
    }

    var federatedSignOutCalled = false
    func federatedSignOut(presentationAnchor: UIWindow) async throws {
        federatedSignOutCalled = true
    }
}
