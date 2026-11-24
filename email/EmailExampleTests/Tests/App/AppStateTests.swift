//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import XCTest
@testable import EmailExample

@MainActor
class AppStateTests: XCTestCase {

    // MARK: - Properties

    var testUtility: EmailExampleTestUtility!
    var instanceUnderTest: AppState!

    // MARK: - Lifecycle

    override func setUp() {
        testUtility = EmailExampleTestUtility()
        instanceUnderTest = AppState()
    }

    // MARK: - Tests

    func test_startsOnSignIn() {
        XCTAssertEqual(instanceUnderTest.screen, .signIn(sessionExpired: false))
    }

    func test_didSignIn_showsHomeWithAFreshNavigationStack() {
        instanceUnderTest.didSignIn()
        instanceUnderTest.router.push(HomeRoute.entitlements)
        instanceUnderTest.didSignOut()

        instanceUnderTest.didSignIn()

        XCTAssertEqual(instanceUnderTest.screen, .home)
        XCTAssertTrue(instanceUnderTest.router.path.isEmpty)
    }

    func test_didSignOut_showsSignIn() {
        instanceUnderTest.didSignIn()

        instanceUnderTest.didSignOut()

        XCTAssertEqual(instanceUnderTest.screen, .signIn(sessionExpired: false))
    }

    func test_sessionExpiringWhileSignedIn_showsSignInSayingSo() {
        instanceUnderTest.didSignIn()

        instanceUnderTest.sessionExpiryDidChange(hasExpired: true)

        XCTAssertEqual(instanceUnderTest.screen, .signIn(sessionExpired: true))
    }

    func test_sessionExpiryWhileOnSignIn_staysOnSignIn() {
        instanceUnderTest.sessionExpiryDidChange(hasExpired: true)

        XCTAssertEqual(instanceUnderTest.screen, .signIn(sessionExpired: false))
    }

    func test_sessionNoLongerExpired_staysOnHome() {
        instanceUnderTest.didSignIn()

        instanceUnderTest.sessionExpiryDidChange(hasExpired: false)

        XCTAssertEqual(instanceUnderTest.screen, .home)
    }

    // MARK: - Tests: Router

    func test_router_popToDepth_goesBackPastTheScreensAbove() {
        let router = Router()
        router.push(HomeRoute.entitlements)
        router.push(HomeRoute.userDetails)
        router.push(HomeRoute.keyImportExport)

        router.pop(toDepth: 1)

        XCTAssertEqual(router.path.count, 1)
    }
}
