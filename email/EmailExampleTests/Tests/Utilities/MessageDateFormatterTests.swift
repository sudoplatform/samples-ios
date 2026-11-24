//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import XCTest
@testable import EmailExample

class MessageDateFormatterTests: XCTestCase {

    // MARK: - Properties

    let calendar = Calendar(identifier: .gregorian)

    /// A fixed "now", mid afternoon, so the day boundaries are well away from it.
    let now = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 3, day: 18, hour: 15, minute: 30))!

    var startOfToday: Date {
        calendar.startOfDay(for: now)
    }

    func daysBeforeToday(_ days: Int) -> Date {
        calendar.date(byAdding: .day, value: -days, to: startOfToday)!
    }

    // MARK: - Tests

    func test_today_showsTheTime() {
        XCTAssertEqual(MessageDateFormatter.string(for: now, now: now), now.getFormattedDate(format: "HH:mm"))
        XCTAssertEqual(MessageDateFormatter.string(for: startOfToday, now: now), startOfToday.getFormattedDate(format: "HH:mm"))
    }

    func test_yesterday_showsYesterday() {
        XCTAssertEqual(MessageDateFormatter.string(for: startOfToday - 1, now: now), "Yesterday")
        XCTAssertEqual(MessageDateFormatter.string(for: daysBeforeToday(1), now: now), "Yesterday")
    }

    func test_earlierThisWeek_showsTheWeekday() {
        let endOfTwoDaysAgo = daysBeforeToday(1) - 1
        XCTAssertEqual(MessageDateFormatter.string(for: endOfTwoDaysAgo, now: now), endOfTwoDaysAgo.getFormattedDate(format: "EEEE"))
        XCTAssertEqual(MessageDateFormatter.string(for: daysBeforeToday(6), now: now), daysBeforeToday(6).getFormattedDate(format: "EEEE"))
    }

    func test_olderThanAWeek_showsTheDate() {
        let olderDate = daysBeforeToday(6) - 1
        XCTAssertEqual(MessageDateFormatter.string(for: olderDate, now: now), olderDate.getFormattedDate(format: "MMM d, yyyy"))
    }

    func test_future_showsTheDate() {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday)!
        XCTAssertEqual(MessageDateFormatter.string(for: tomorrow, now: now), tomorrow.getFormattedDate(format: "MMM d, yyyy"))
    }
}
