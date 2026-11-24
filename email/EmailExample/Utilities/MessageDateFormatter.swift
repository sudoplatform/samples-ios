//
// Copyright © 2026 Anonyome Labs, Inc. All rights reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import Foundation

/// Formats a message's date the way mail apps do: a time for today, "Yesterday", a weekday within the last week, otherwise
/// the date.
enum MessageDateFormatter {

    /// Formats a date relative to now.
    ///
    /// - Today: hour and minute, e.g. `11:52`.
    /// - Yesterday: `Yesterday`.
    /// - Earlier in the last week: the weekday, e.g. `Monday`.
    /// - Anything older, or in the future: month, day and year, e.g. `Jul 11, 2004`.
    ///
    /// - Parameters:
    ///   - date: The date to format.
    ///   - now: The current time. Tests pass a fixed one.
    /// - Returns: The formatted date.
    static func string(for date: Date, now: Date = Date()) -> String {
        let calendar = Calendar(identifier: .gregorian)
        let startOfToday = calendar.startOfDay(for: now)
        guard
            let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday),
            let startOfYesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday),
            let sixDaysAgo = calendar.date(byAdding: .day, value: -6, to: startOfToday)
        else {
            return date.getFormattedDate(format: "MMM d, yyyy")
        }
        if date >= startOfTomorrow || date < sixDaysAgo {
            return date.getFormattedDate(format: "MMM d, yyyy")
        } else if date >= startOfToday {
            return date.getFormattedDate(format: "HH:mm")
        } else if date >= startOfYesterday {
            return "Yesterday"
        } else {
            return date.getFormattedDate(format: "EEEE")
        }
    }
}
