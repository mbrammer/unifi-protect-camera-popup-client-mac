import Foundation

/// One stop of the mute slider (popup and menu bar): 15 Min … 24 Std and „Heute“ (rest of the day).
/// Raw values are stored (last choice), so they must never change.
public enum MutePreset: String, CaseIterable, Codable, Sendable {
    case minutes15 = "15m"
    case minutes30 = "30m"
    case hours1 = "1h"
    case hours2 = "2h"
    case hours3 = "3h"
    case hours4 = "4h"
    case hours6 = "6h"
    case hours8 = "8h"
    case hours12 = "12h"
    case hours24 = "24h"
    case today

    /// Slider position before the user picked one.
    public static let initial: MutePreset = .minutes15

    /// Fixed length; nil for `today`, whose length depends on the time of day.
    public var duration: TimeInterval? {
        switch self {
        case .minutes15: return 15 * 60
        case .minutes30: return 30 * 60
        case .hours1: return 3600
        case .hours2: return 2 * 3600
        case .hours3: return 3 * 3600
        case .hours4: return 4 * 3600
        case .hours6: return 6 * 3600
        case .hours8: return 8 * 3600
        case .hours12: return 12 * 3600
        case .hours24: return 24 * 3600
        case .today: return nil
        }
    }

    /// End of a mute started at `now`. `today` ends at the next local midnight (DST-safe).
    public func end(from now: Date, calendar: Calendar = .current) -> Date {
        if let duration { return now.addingTimeInterval(duration) }
        let startOfToday = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: 1, to: startOfToday) ?? now.addingTimeInterval(24 * 3600)
    }

    /// Slider stop label: „15 Min“, „1 Std“, „Heute (bis 24:00)“.
    public var sliderLabel: String {
        switch self {
        case .minutes15: return "15 Min"
        case .minutes30: return "30 Min"
        case .today: return "Heute (bis 24:00)"
        default: return "\(hours) Std"
        }
    }

    /// Confirm button: „für 15 Minuten“, „für 1 Stunde“, „für 2 Stunden“, „für heute“.
    public var buttonTitle: String {
        switch self {
        case .minutes15: return "für 15 Minuten"
        case .minutes30: return "für 30 Minuten"
        case .hours1: return "für 1 Stunde"
        case .today: return "für heute"
        default: return "für \(hours) Stunden"
        }
    }

    private var hours: Int { Int((duration ?? 0) / 3600) }

    /// Tolerant: an unknown stored value is no reason to fail the settings file.
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = MutePreset(rawValue: raw) ?? .initial
    }
}
