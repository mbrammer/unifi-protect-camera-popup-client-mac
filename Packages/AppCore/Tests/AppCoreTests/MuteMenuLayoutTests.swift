import XCTest
@testable import AppCore

final class MuteMenuLayoutTests: XCTestCase {
    /// Header 22 + insets 12 + gaps 10 + button 26 + slider insets 16.
    private let fixed: CGFloat = 86
    private let stops = 11

    private func bottom(_ fit: MuteMenuLayout.Fit) -> CGFloat {
        fit.top + fixed + fit.pitch * CGFloat(stops - 1)
    }

    func testTallPopupUsesFullPitchBelowTheButtons() {
        let fit = MuteMenuLayout.fit(height: 400, fixedHeight: fixed, stops: stops)
        XCTAssertEqual(fit, .init(top: 40, pitch: 16))
        XCTAssertEqual(MuteMenuLayout.labels(pitch: fit.pitch), .all)
    }

    func testMediumPopupShrinksPitchAndStaysInside() {
        let fit = MuteMenuLayout.fit(height: 225, fixedHeight: fixed, stops: stops)
        XCTAssertEqual(fit.top, 40)
        XCTAssertEqual(fit.pitch, 9.1, accuracy: 0.01)
        XCTAssertLessThanOrEqual(bottom(fit), 225 - MuteMenuLayout.bottomMargin + 0.001)
        XCTAssertEqual(MuteMenuLayout.labels(pitch: fit.pitch), .alternate)
    }

    func testSmallestStackedPopupMovesMenuUpAndKeepsButtonInside() {
        let fit = MuteMenuLayout.fit(height: 160, fixedHeight: fixed, stops: stops)
        XCTAssertEqual(fit.top, 6)
        XCTAssertEqual(fit.pitch, 6, accuracy: 0.01)
        XCTAssertLessThanOrEqual(bottom(fit), 160 - MuteMenuLayout.bottomMargin + 0.001)
        XCTAssertEqual(MuteMenuLayout.labels(pitch: fit.pitch), .chosenOnly)
    }

    func testBetweenMovesUpOnlyAsFarAsNeeded() {
        let fit = MuteMenuLayout.fit(height: 200, fixedHeight: fixed, stops: stops)
        XCTAssertEqual(fit.pitch, 8)
        XCTAssertEqual(fit.top, 26)
        XCTAssertEqual(bottom(fit), 192)
    }

    func testUsualPopupHeightsGetFullPitch() {
        XCTAssertEqual(MuteMenuLayout.fit(height: 300, fixedHeight: fixed, stops: stops), .init(top: 40, pitch: 16))
        XCTAssertEqual(MuteMenuLayout.fit(height: 290, fixedHeight: fixed, stops: stops).pitch, 15.6, accuracy: 0.01)
    }
}
