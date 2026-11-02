import Foundation

/// Which triggers a camera supports (`ProtectCamera.supportedTriggers`) versus what is stored for
/// it. `supported == nil` always means "unknown" (no camera data): behaviour stays as before.
extension TriggerKind {
    /// Read fallback for saved entries that have no `triggers` key at all. Frozen on purpose: old
    /// user data must keep reading as it always did. NOT the default for new cameras.
    public static let legacyDecodeFallback: Set<TriggerKind> = [.ring, .person]

    /// Default for cameras added by the onboarding (before the camera's support is applied). Entries
    /// the user creates or links in the settings start empty. NOT the read fallback for old saved data.
    public static let newCameraBase: Set<TriggerKind> = [.motion]

    /// Triggers of a newly created camera entry: what is switched on in Protect for the camera
    /// (`enabledSmart`, object and audio kinds) plus the doorbell ring, limited to what the camera
    /// supports (not limited while the support is unknown). Motion only when no smart detection is
    /// switched on or `enabledSmart` is unknown (nil). Never line crossings.
    public static func newCameraDefault(
        supported: Set<TriggerKind>?,
        enabledSmart: Set<TriggerKind>? = nil
    ) -> Set<TriggerKind> {
        var result = (enabledSmart ?? []).filter { !$0.isLine && $0 != .motion && $0 != .ring }
        if let supported {
            result.formIntersection(supported)
            if supported.contains(.ring) { result.insert(.ring) }
        }
        if !result.contains(where: { $0 != .ring }) { result.formUnion(newCameraBase) }
        if let supported { result.formIntersection(supported) }
        return result
    }

    /// Stored triggers the camera cannot detect: kept in the settings (a later firmware may add
    /// them), shown as „nicht verfügbar“, not counted. Empty while the support is unknown.
    public static func unavailable(stored: Set<TriggerKind>, supported: Set<TriggerKind>?) -> Set<TriggerKind> {
        guard let supported else { return [] }
        return stored.subtracting(supported)
    }

    /// Kinds an event rule offers, in chip order. Known support: stored ∩ supported, if that is empty
    /// everything supported. Unknown support: what is switched on in Protect (`enabled`), without
    /// camera data the common kinds. The suggested kind for a new rule is the first one.
    public static func ruleKinds(
        stored: Set<TriggerKind>,
        supported: Set<TriggerKind>?,
        enabled: Set<TriggerKind>?
    ) -> [TriggerKind] {
        if let supported {
            let both = stored.intersection(supported)
            return displayOrder.filter((both.isEmpty ? supported : both).contains)
        }
        guard let enabled else { return [.ring, .person, .vehicle, .animal, .package, .motion] }
        return displayOrder.filter(enabled.contains)
    }

    /// Chip labels of the unavailable stored triggers in chip order, without duplicates (a line
    /// crossing shares its chip text with the object).
    public static func unavailableLabels(stored: Set<TriggerKind>, supported: Set<TriggerKind>?) -> [String] {
        let missing = unavailable(stored: stored, supported: supported)
        var seen = Set<String>()
        return displayOrder.filter(missing.contains).map(\.chipLabel).filter { seen.insert($0).inserted }
    }
}
