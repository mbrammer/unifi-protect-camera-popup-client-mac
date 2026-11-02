import XCTest
@testable import ProtectKit

final class TriggerSupportTests: XCTestCase {
    func testNewCameraDefaultFollowsEnabledSmartDetections() {
        let supported: Set<TriggerKind> = [.motion, .person, .vehicle, .animal, .personLine]
        XCTAssertEqual(TriggerKind.newCameraDefault(supported: supported, enabledSmart: [.person, .animal]), [.person, .animal])
        // only supported ones, no lines, no motion next to smart detections
        XCTAssertEqual(TriggerKind.newCameraDefault(supported: [.motion, .person], enabledSmart: [.person, .vehicle, .personLine, .motion]), [.person])
    }

    func testNewCameraDefaultIsMotionWithoutSmartDetections() {
        XCTAssertEqual(TriggerKind.newCameraDefault(supported: [.motion, .person], enabledSmart: []), [.motion])
        XCTAssertEqual(TriggerKind.newCameraDefault(supported: [.motion, .person], enabledSmart: nil), [.motion])
        // switched on in Protect but not supported by the camera: counts as none
        XCTAssertEqual(TriggerKind.newCameraDefault(supported: [.motion], enabledSmart: [.person]), [.motion])
    }

    func testNewCameraDefaultAddsRingOnDoorbells() {
        XCTAssertEqual(TriggerKind.newCameraDefault(supported: [.motion, .person, .ring], enabledSmart: [.person]), [.person, .ring])
        XCTAssertEqual(TriggerKind.newCameraDefault(supported: [.motion, .person, .ring], enabledSmart: []), [.motion, .ring])
        XCTAssertEqual(TriggerKind.newCameraDefault(supported: [.motion, .ring]), [.motion, .ring])
    }

    func testNewCameraDefaultUnknownSupportKeepsEnabledSmart() {
        XCTAssertEqual(TriggerKind.newCameraDefault(supported: nil, enabledSmart: [.person, .personLine]), [.person])
    }

    func testDecodedEnabledSmartTriggers() throws {
        let cam = try decode(#"[{"id":"c","name":"K","type":"G4 Doorbell","state":"CONNECTED","featureFlags":{"smartDetectTypes":["person","vehicle"]},"smartDetectSettings":{"objectTypes":["person"],"audioTypes":[]}}]"#)
        XCTAssertEqual(cam.enabledSmartTriggers, [.person])
        XCTAssertEqual(TriggerKind.newCameraDefault(supported: cam.knownSupportedTriggers, enabledSmart: cam.enabledSmartTriggers), [.person, .ring])
        let none = try decode(#"[{"id":"c","name":"K","state":"CONNECTED","featureFlags":{"smartDetectTypes":["person"]},"smartDetectSettings":{"objectTypes":[]}}]"#)
        XCTAssertEqual(none.enabledSmartTriggers, [])
        let missing = try decode(#"[{"id":"c","name":"K","state":"CONNECTED","featureFlags":{"smartDetectTypes":["person"]}}]"#)
        XCTAssertNil(missing.enabledSmartTriggers)
        XCTAssertEqual(TriggerKind.newCameraDefault(supported: missing.knownSupportedTriggers, enabledSmart: missing.enabledSmartTriggers), [.motion])
    }

    func testNewCameraDefaultIsMotionWhereSupported() {
        XCTAssertEqual(TriggerKind.newCameraDefault(supported: [.motion]), [.motion])
    }

    func testNewCameraDefaultUnknownSupportIsPlainMotion() {
        XCTAssertEqual(TriggerKind.newCameraDefault(supported: nil), [.motion])
    }

    func testNewCameraDefaultIsEmptyWhenMotionUnsupported() {
        XCTAssertEqual(TriggerKind.newCameraDefault(supported: [.person]), [])
    }

    func testReadFallbackStaysRingAndPersonAndIsSeparateFromNewDefault() {
        XCTAssertEqual(TriggerKind.legacyDecodeFallback, [.ring, .person])
        XCTAssertNotEqual(TriggerKind.legacyDecodeFallback, TriggerKind.newCameraBase)
    }

    func testChipStateUnavailableKeepsStoredSetUntouched() {
        let stored: Set<TriggerKind> = [.ring, .person, .motion]
        let supported: Set<TriggerKind> = [.motion]
        XCTAssertEqual(TriggerKind.unavailable(stored: stored, supported: supported), [.ring, .person])
        XCTAssertEqual(stored, [.ring, .person, .motion])
    }

    func testUnknownSupportMarksNothingUnavailable() {
        let stored: Set<TriggerKind> = [.ring, .person]
        XCTAssertEqual(TriggerKind.unavailable(stored: stored, supported: nil), [])
        XCTAssertEqual(TriggerKind.unavailableLabels(stored: stored, supported: nil), [])
    }

    func testChipsIncludeUnavailableStoredKindsInDisplayOrder() {
        let chips = TriggerKind.chips(enabled: [.motion], unavailable: [.person, .ring, .personLine])
        XCTAssertEqual(chips.detections, [.ring, .person, .motion])
        XCTAssertEqual(chips.lines, [.personLine])
        XCTAssertEqual(TriggerKind.chips(enabled: [.motion, .person]).detections, [.person, .motion])
    }

    func testUnavailableLabelsFollowChipOrderWithoutDuplicates() {
        XCTAssertEqual(TriggerKind.unavailableLabels(stored: [.person, .ring], supported: [.motion]), ["Klingel", "Person"])
        XCTAssertEqual(TriggerKind.unavailableLabels(stored: [.person, .personLine], supported: [.motion]), ["Person"])
    }

    func testDecodedCameraWithoutDoorbellOrAIMarksStoredTriggersUnavailable() throws {
        let json = #"[{"id":"c","name":"Keller","type":"G3 Instant","state":"CONNECTED","featureFlags":{}}]"#
        let cam = try XCTUnwrap(try JSONDecoder().decode([ProtectCamera].self, from: Data(json.utf8)).first)
        XCTAssertEqual(TriggerKind.unavailable(stored: [.ring, .person], supported: cam.supportedTriggers), [.ring, .person])
        XCTAssertEqual(TriggerKind.newCameraDefault(supported: cam.supportedTriggers), [.motion])
    }

    private func decode(_ json: String) throws -> ProtectCamera {
        try XCTUnwrap(try JSONDecoder().decode([ProtectCamera].self, from: Data(json.utf8)).first)
    }

    func testCameraWithoutFeatureFlagsHasUnknownSupport() throws {
        for json in [
            #"[{"id":"c","name":"Alt","state":"CONNECTED"}]"#,
            #"[{"id":"c","name":"Alt","state":"CONNECTED","featureFlags":null}]"#,
            #"[{"id":"c","name":"Alt","state":"CONNECTED","featureFlags":"kaputt"}]"#,
        ] {
            let cam = try decode(json)
            XCTAssertNil(cam.knownSupportedTriggers)
            XCTAssertEqual(cam.supportedTriggers, [.motion]) // popup users unchanged
            XCTAssertEqual(TriggerKind.unavailable(stored: [.ring, .person], supported: cam.knownSupportedTriggers), [])
            XCTAssertEqual(TriggerKind.newCameraDefault(supported: cam.knownSupportedTriggers), [.motion])
        }
    }

    func testCameraWithFeatureFlagsWithoutSmartTypesSupportsOnlyMotion() throws {
        let cam = try decode(#"[{"id":"c","name":"K","state":"CONNECTED","featureFlags":{"hasMic":true}}]"#)
        XCTAssertEqual(cam.knownSupportedTriggers, [.motion])
    }

    func testFixtureCamerasKnownSupportMatchesSupported() throws {
        let cam = try decode(#"[{"id":"c","name":"K","type":"UVC G4 Doorbell","state":"CONNECTED","featureFlags":{"smartDetectTypes":["person"]}}]"#)
        XCTAssertEqual(cam.knownSupportedTriggers, cam.supportedTriggers)
    }

    func testRuleKindsKnownSupportUsesStoredIntersectionElseSupported() {
        // Pflichtfall: gespeichert {ring, person}, unterstützt {motion} -> angeboten {motion}, Vorgabe motion
        let kinds = TriggerKind.ruleKinds(stored: [.ring, .person], supported: [.motion], enabled: [.motion, .person])
        XCTAssertEqual(kinds, [.motion])
        XCTAssertEqual(kinds.first, .motion)
        XCTAssertEqual(TriggerKind.ruleKinds(stored: [.motion, .person, .ring], supported: [.motion, .person], enabled: nil), [.person, .motion])
        XCTAssertEqual(TriggerKind.ruleKinds(stored: [], supported: [.motion, .ring], enabled: nil), [.ring, .motion])
    }

    func testRuleKindsUnknownSupportKeepsOldBehaviour() {
        XCTAssertEqual(TriggerKind.ruleKinds(stored: [.ring], supported: nil, enabled: [.motion, .person, .ring]), [.ring, .person, .motion])
        XCTAssertEqual(TriggerKind.ruleKinds(stored: [.ring], supported: nil, enabled: nil), [.ring, .person, .vehicle, .animal, .package, .motion])
    }

    /// Gemeinsamer Testvektor mit Android: Text siehe DisplayTextTests ("aus (ohne Person, Tier +1)").
    func testSharedVectorLabels() {
        XCTAssertEqual(
            TriggerKind.unavailableLabels(stored: [.vehicle, .animal, .personLine, .person], supported: [.motion]),
            ["Person", "Tier", "Fahrzeug"]
        )
    }
}
