import Foundation

// Run with QuotaReader.swift as the other source file.
@main
enum ResetDisplayTests {
    static func main() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let week: [String: Any] = ["rateLimits": ["limitId": "codex",
            "primary": ["windowDurationMins": 10080, "usedPercent": 44, "resetsAt": now.timeIntervalSince1970 + 90_000]]]
        func credit(_ seconds: Double?, _ status: String = "available") -> [String: Any] {
            ["expiresAt": seconds.map { now.timeIntervalSince1970 + $0 } as Any? ?? NSNull(), "status": status]
        }
        func summary(_ count: Int, _ rows: [[String: Any]]?) -> [String: Any] {
            ["availableCount": count, "credits": rows as Any? ?? NSNull()]
        }
        func read(_ bank: Any?, weekly: Bool = true) throws -> AccountReading {
            var document = weekly ? week : [:]
            document["rateLimitResetCredits"] = bank
            return try accountReading(from: JSONSerialization.data(withJSONObject: document), now: now)
        }
        func display(_ count: Int, _ rows: [[String: Any]]?) throws -> BankDisplay {
            BankDisplay(try read(summary(count, rows)).bank, at: now)
        }
        let boundary = try display(4, [credit(expirationNotice), credit(-1), credit(expirationNotice + 1), credit(20, "redeemed")])
        precondition(boundary.count == 4 && boundary.expiringCount == 1)
        let noWarning = try display(4, [credit(expirationNotice + 1), credit(0), credit(nil), credit(15, "redeeming")])
        precondition(noWarning.expiringCount == 0)
        let multiple = try display(3, [credit(5 * 86400), credit(3600), credit(nil)])
        precondition(multiple.expiringCount == 2)
        let capped = try display(8, [credit(300)])
        precondition(capped.count == 8 && capped.expiringCount == 1 && capped.coverage != nil)
        let countOnly = try display(3, nil)
        precondition(countOnly.count == 3 && countOnly.expiringCount == 0 && countOnly.detail.contains("unavailable"))
        let zero = try display(0, [])
        precondition(zero.count == 0 && zero.expiringCount == 0)
        for missing in [nil, NSNull(), ["availableCount": "unexpected"]] as [Any?] {
            let sample = try read(missing)
            precondition(sample.weekly?.remaining == 56 && sample.bank == nil)
        }
        let bankOnly = try read(summary(2, [credit(nil)]), weekly: false)
        precondition(bankOnly.weekly == nil && bankOnly.bank?.availableCount == 2)
        for (seconds, expected) in [(259_199, "3d"), (172_800, "2d"), (90_000, "25h"), (86_400, "24h"), (86_399, "24h"),
                                    (3600, "1h"), (3599, "59m"), (60, "1m"), (1, "<1m")] {
            precondition(countdown(to: now.addingTimeInterval(Double(seconds)), from: now) == expected)
        }
        precondition(countdown(to: now, from: now) == nil)
        print("Passed countdown, bank balance, expiration boundary, status, and partial-data checks.")
    }
}
