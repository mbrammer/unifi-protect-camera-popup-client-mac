import XCTest
@testable import AppCore

final class MutePresetTests: XCTestCase {
    private var berlin: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    private func date(_ iso: String) -> Date {
        ISO8601DateFormatter().date(from: iso)!
    }

    func testStopsInOrder() {
        XCTAssertEqual(MutePreset.allCases.map(\.sliderLabel), [
            "15 Min", "30 Min", "1 Std", "2 Std", "3 Std", "4 Std", "6 Std", "8 Std", "12 Std", "24 Std", "Heute (bis 24:00)",
        ])
    }

    func testButtonTitles() {
        XCTAssertEqual(MutePreset.minutes15.buttonTitle, "für 15 Minuten")
        XCTAssertEqual(MutePreset.hours1.buttonTitle, "für 1 Stunde")
        XCTAssertEqual(MutePreset.hours2.buttonTitle, "für 2 Stunden")
        XCTAssertEqual(MutePreset.hours24.buttonTitle, "für 24 Stunden")
        XCTAssertEqual(MutePreset.today.buttonTitle, "für heute")
    }

    func testFixedLengths() {
        let now = date("2026-12-02T10:20:00+01:00")
        XCTAssertEqual(MutePreset.minutes30.end(from: now, calendar: berlin), date("2026-12-02T10:50:00+01:00"))
        XCTAssertEqual(MutePreset.hours12.end(from: now, calendar: berlin), date("2026-12-02T22:20:00+01:00"))
    }

    func testTodayEndsAtNextMidnight() {
        let now = date("2026-12-02T10:20:00+01:00")
        XCTAssertEqual(MutePreset.today.end(from: now, calendar: berlin), date("2026-12-03T00:00:00+01:00"))
    }

    func testTodayOnDSTDayEndsAtLocalMidnight() {
        // 25.10.2026 has 25 hours in Berlin; +24 h would end at 23:00.
        let now = date("2026-10-25T01:00:00+02:00")
        XCTAssertEqual(MutePreset.today.end(from: now, calendar: berlin), date("2026-10-26T00:00:00+01:00"))
    }

    func testCodableRoundTripAndUnknownValue() throws {
        let data = try JSONEncoder().encode([MutePreset.hours6, .today])
        XCTAssertEqual(try JSONDecoder().decode([MutePreset].self, from: data), [.hours6, .today])
        XCTAssertEqual(try JSONDecoder().decode([MutePreset].self, from: Data(#"["5h"]"#.utf8)), [.initial])
    }
}
