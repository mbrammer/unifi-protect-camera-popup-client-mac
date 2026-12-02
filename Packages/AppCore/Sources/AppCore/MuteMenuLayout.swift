import CoreGraphics

/// Where the popup mute menu sits and how far apart its slider stops are, for a popup of a given
/// height. Popups shrink down to 160 pt when stacked; the confirm button must always stay inside.
public enum MuteMenuLayout {
    public enum Labels: Equatable, Sendable {
        /// Every stop labelled.
        case all
        /// Every other stop and the chosen one.
        case alternate
        /// Only the chosen stop.
        case chosenOnly
    }

    public struct Fit: Equatable, Sendable {
        /// Menu top below the popup top.
        public let top: CGFloat
        /// Distance between two slider stops.
        public let pitch: CGFloat
    }

    /// Below the mute button (top 10, 24 high) with a 6 gap.
    public static let preferredTop: CGFloat = 40
    public static let minimumTop: CGFloat = 6
    public static let bottomMargin: CGFloat = 8
    public static let maximumPitch: CGFloat = 16
    public static let minimumPitch: CGFloat = 4

    /// - Parameters:
    ///   - height: popup (chrome) height.
    ///   - fixedHeight: menu height without the stop distances (header, insets, button).
    ///   - stops: number of slider stops.
    /// Prefers top 40 and pitch ≤ 16; only when even pitch 8 does not fit there, the menu moves
    /// up (over the buttons row) and the pitch shrinks further, down to 4.
    public static func fit(height: CGFloat, fixedHeight: CGFloat, stops: Int) -> Fit {
        let gaps = CGFloat(max(stops - 1, 1))
        func pitch(top: CGFloat) -> CGFloat {
            (height - top - bottomMargin - fixedHeight) / gaps
        }
        let atPreferred = pitch(top: preferredTop)
        if atPreferred >= 8 {
            return Fit(top: preferredTop, pitch: min(atPreferred, maximumPitch))
        }
        let squeezed = min(max(pitch(top: minimumTop), minimumPitch), 8)
        let top = height - bottomMargin - fixedHeight - squeezed * gaps
        return Fit(top: min(max(top, minimumTop), preferredTop), pitch: squeezed)
    }

    public static func labels(pitch: CGFloat) -> Labels {
        if pitch >= 13 { return .all }
        if pitch >= 9 { return .alternate }
        return .chosenOnly
    }
}
