import Foundation

/// Which triggers a camera supports (`ProtectCamera.supportedTriggers`) versus what is stored for
/// it. `supported == nil` always means "unknown" (no camera data): behaviour stays as before.
extension TriggerKind {
    /// Read fallback for saved entries that have no `triggers` key at all. Frozen on purpose: old
    /// user data must keep reading as it always did. NOT the default for new cameras.
    public static let legacyDecodeFallback: Set<TriggerKind> = [.ring, .person]

    /// Default for a newly created camera entry (before the camera's support is applied). NOT the
    /// read fallback for old saved data.
    public static let newCameraBase: Set<TriggerKind> = [.motion]

    /// Triggers of a newly created camera entry: `newCameraBase` limited to what the camera
    /// supports; the plain base while the support is unknown.
    public static func newCameraDefault(supported: Set<TriggerKind>?) -> Set<TriggerKind> {
        guard let supported else { return newCameraBase }
        return newCameraBase.intersection(supported)
    }

    /// Stored triggers the camera cannot detect: kept in the settings (a later firmware may add
    /// them), shown as „nicht verfügbar“, not counted. Empty while the support is unknown.
    public static func unavailable(stored: Set<TriggerKind>, supported: Set<TriggerKind>?) -> Set<TriggerKind> {
        guard let supported else { return [] }
        return stored.subtracting(supported)
    }

    /// Stored triggers that count: `stored ∩ supported`; all stored while the support is unknown.
    public static func counted(stored: Set<TriggerKind>, supported: Set<TriggerKind>?) -> Set<TriggerKind> {
        guard let supported else { return stored }
        return stored.intersection(supported)
    }

    /// Chip labels of the unavailable stored triggers in chip order, without duplicates (a line
    /// crossing shares its chip text with the object).
    public static func unavailableLabels(stored: Set<TriggerKind>, supported: Set<TriggerKind>?) -> [String] {
        let missing = unavailable(stored: stored, supported: supported)
        var seen = Set<String>()
        return displayOrder.filter(missing.contains).map(\.chipLabel).filter { seen.insert($0).inserted }
    }
}
