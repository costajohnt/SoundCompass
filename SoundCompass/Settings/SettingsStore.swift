import Combine
import Foundation
import SwiftUI

/// User-facing configuration for SoundCompass, backed by `UserDefaults`
/// so values survive across launches with no extra persistence code.
///
/// `SettingsStore` is an `ObservableObject` so the SwiftUI settings sheet
/// can bind directly to its properties, and so `AudioDirectionDetector`
/// can subscribe via Combine to the settings that affect DSP behavior.
final class SettingsStore: ObservableObject {

    // MARK: - Enumerations

    enum Sensitivity: String, CaseIterable, Identifiable {
        case low
        case medium
        case high

        var id: String { rawValue }

        var label: String {
            switch self {
            case .low:    return String(localized: "Calm")
            case .medium: return String(localized: "Balanced")
            case .high:   return String(localized: "Snappy")
            }
        }

        var description: String {
            switch self {
            case .low:
                return String(localized: "Smoothest, slowest to react. Good for background monitoring.")
            case .medium:
                return String(localized: "Default balance between responsiveness and stability.")
            case .high:
                return String(localized: "Jumps to new directions immediately. Good for brief, loud sounds.")
            }
        }

        /// Weight of the new sample when blending into the smoothed value.
        /// Larger = more responsive / less smoothed.
        var directionBlend: Double {
            switch self {
            case .low:    return 0.15
            case .medium: return 0.25
            case .high:   return 0.45
            }
        }

        /// Same idea for magnitude.
        var magnitudeBlend: Double {
            switch self {
            case .low:    return 0.30
            case .medium: return 0.40
            case .high:   return 0.60
            }
        }
    }

    /// Which ear the user hears with. Drives the passthrough panner.
    /// `.unspecified` means the user hasn't chosen yet; passthrough then
    /// plays to both ears.
    enum HearingEar: String, CaseIterable, Identifiable {
        case unspecified
        case left
        case right

        var id: String { rawValue }

        var label: String {
            switch self {
            case .unspecified: return String(localized: "Not specified")
            case .left:        return String(localized: "Left")
            case .right:       return String(localized: "Right")
            }
        }

        /// Pan for `AVAudioMixerNode` (`-1` = hard left, `+1` = hard right).
        var pan: Float {
            switch self {
            case .left:        return -1.0
            case .right:       return  1.0
            case .unspecified: return  0
            }
        }
    }

    /// Color scheme override. The app's visual design is dark-theme
    /// first, but `.system` lets users who prefer light mode override.
    enum Theme: String, CaseIterable, Identifiable {
        case system
        case dark
        case light

        var id: String { rawValue }

        var label: String {
            switch self {
            case .system: return String(localized: "System")
            case .dark:   return String(localized: "Dark")
            case .light:  return String(localized: "Light")
            }
        }
    }

    enum HapticStrength: String, CaseIterable, Identifiable {
        case off
        case light
        case strong

        var id: String { rawValue }

        var label: String {
            switch self {
            case .off:    return String(localized: "Off")
            case .light:  return String(localized: "Light")
            case .strong: return String(localized: "Strong")
            }
        }

        /// Floor intensity (0…1) passed to `CHHapticEvent`.
        var intensity: Float {
            switch self {
            case .off:    return 0
            case .light:  return 0.45
            case .strong: return 1.0
            }
        }
    }

    /// Band the ILD is measured in when `ildHighBand` is on. Apple's
    /// beamformer has essentially no left/right directivity below ~1 kHz,
    /// so restricting the level comparison to 1–8 kHz is expected to make
    /// the cue larger relative to ambient jitter. Off by default until it
    /// has been measured on more than one device (see AUDIT.md H6).
    static let highBandILDRange: ClosedRange<Double> = 1_000...8_000

    // MARK: - Published state

    @Published var sensitivity: Sensitivity {
        didSet { defaults.set(sensitivity.rawValue, forKey: Keys.sensitivity) }
    }

    @Published var hapticStrength: HapticStrength {
        didSet { defaults.set(hapticStrength.rawValue, forKey: Keys.haptics) }
    }

    @Published var speechEnabled: Bool {
        didSet { defaults.set(speechEnabled, forKey: Keys.speech) }
    }

    @Published var speechRate: Double {
        didSet { defaults.set(speechRate, forKey: Keys.speechRate) }
    }

    @Published var showDebugStats: Bool {
        didSet { defaults.set(showDebugStats, forKey: Keys.debug) }
    }

    @Published var hearingEar: HearingEar {
        didSet { defaults.set(hearingEar.rawValue, forKey: Keys.hearingEar) }
    }

    @Published var hazardAlerts: Bool {
        didSet { defaults.set(hazardAlerts, forKey: Keys.hazardAlerts) }
    }

    @Published var speechVoiceIdentifier: String? {
        didSet { defaults.set(speechVoiceIdentifier, forKey: Keys.voice) }
    }

    @Published var passthroughEnabled: Bool {
        didSet { defaults.set(passthroughEnabled, forKey: Keys.passthrough) }
    }

    @Published var theme: Theme {
        didSet { defaults.set(theme.rawValue, forKey: Keys.theme) }
    }

    /// Per-device ILD gain stored by the calibration screen; `nil` means
    /// `DirectionEstimator.defaultIldGain`.
    @Published var ildGain: Double? {
        didSet {
            if let ildGain {
                defaults.set(ildGain, forKey: Keys.ildGain)
            } else {
                defaults.removeObject(forKey: Keys.ildGain)
            }
        }
    }

    /// Measure the ILD in `highBandILDRange` instead of broadband.
    @Published var ildHighBand: Bool {
        didSet { defaults.set(ildHighBand, forKey: Keys.ildHighBand) }
    }

    /// Capture with the stereo image laid out for a landscape hold
    /// (long edge across the body) instead of portrait. Experimental:
    /// the microphones sit at the two ends of the phone, so only a
    /// landscape hold puts the full ~15 cm aperture on the left/right
    /// axis. The compass UI is still portrait-only, so this is for
    /// measuring the cue with the trace, not for daily use yet.
    @Published var captureLandscape: Bool {
        didSet { defaults.set(captureLandscape, forKey: Keys.captureLandscape) }
    }

    private let defaults: UserDefaults

    // MARK: - Init

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.sensitivity = Sensitivity(
            rawValue: defaults.string(forKey: Keys.sensitivity) ?? Sensitivity.medium.rawValue
        ) ?? .medium
        self.hapticStrength = HapticStrength(
            rawValue: defaults.string(forKey: Keys.haptics) ?? HapticStrength.light.rawValue
        ) ?? .light
        self.speechEnabled = defaults.bool(forKey: Keys.speech)
        let storedRate = defaults.double(forKey: Keys.speechRate)
        self.speechRate = storedRate == 0 ? 1.0 : storedRate
        self.showDebugStats = defaults.bool(forKey: Keys.debug)
        self.hearingEar = HearingEar(
            rawValue: defaults.string(forKey: Keys.hearingEar) ?? HearingEar.unspecified.rawValue
        ) ?? .unspecified
        // Hazard alerts default to ON — they're safety-critical, and the
        // user can turn them off in settings if they find them too jumpy.
        if defaults.object(forKey: Keys.hazardAlerts) == nil {
            self.hazardAlerts = true
        } else {
            self.hazardAlerts = defaults.bool(forKey: Keys.hazardAlerts)
        }
        self.speechVoiceIdentifier = defaults.string(forKey: Keys.voice)
        self.passthroughEnabled = defaults.bool(forKey: Keys.passthrough)
        self.theme = Theme(
            rawValue: defaults.string(forKey: Keys.theme) ?? Theme.dark.rawValue
        ) ?? .dark
        let storedGain = defaults.double(forKey: Keys.ildGain)
        self.ildGain = storedGain > 0 ? storedGain : nil
        self.ildHighBand = defaults.bool(forKey: Keys.ildHighBand)
        self.captureLandscape = defaults.bool(forKey: Keys.captureLandscape)
    }

    // MARK: - Keys

    private enum Keys {
        static let sensitivity  = "soundcompass.settings.sensitivity"
        static let haptics      = "soundcompass.settings.haptics"
        static let speech       = "soundcompass.settings.speech"
        static let speechRate   = "soundcompass.settings.speechRate"
        static let debug        = "soundcompass.settings.debug"
        static let hearingEar   = "soundcompass.settings.hearingEar"
        static let hazardAlerts = "soundcompass.settings.hazardAlerts"
        static let voice        = "soundcompass.settings.voice"
        static let passthrough  = "soundcompass.settings.passthrough"
        static let theme        = "soundcompass.settings.theme"
        static let ildGain      = "soundcompass.settings.ildGain"
        static let ildHighBand  = "soundcompass.settings.ildHighBand"
        static let captureLandscape = "soundcompass.settings.captureLandscape"
    }
}
