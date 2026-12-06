import Testing
@testable import WexProtocol

@Suite("Activity age")
struct ActivityAgeTests {
    @Test(arguments: [
        (0.0, "now"), (59, "now"), (60, "1m"), (119, "1m"), (3599, "59m"), (3600, "1h"), (86399, "23h"),
        (86400, "1d"), (604_799, "6d"), (604_800, "1w"), (1_900_000, "3w"),
    ])
    func compactText(seconds: Double, expected: String) {
        #expect(ActivityAge.text(seconds) == expected)
    }

    @Test func oddAgesReadNow() {
        #expect(ActivityAge.text(-30) == "now")
        #expect(ActivityAge.text(.nan) == "now")
        #expect(ActivityAge.text(.infinity) == "now")
    }
}
