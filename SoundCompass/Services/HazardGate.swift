import Foundation

/// Edge-triggered hazard state machine, extracted from
/// `AudioDirectionDetector` so it can be unit-tested.
///
/// A hazard *sound* is whatever the classifier currently labels as one
/// (see `HazardClassifier`). The gate turns that per-frame boolean into
/// a banner state: it rises immediately and falls when the classifier
/// no longer reports a hazard label. `SoundClassifier` expires stale
/// labels, so a siren that has stopped drops its label within a couple
/// of seconds and cannot re-arm the banner for a later loud sound.
///
/// Loudness is deliberately not part of the gate. An earlier version
/// also ended the hazard when the frame was quiet, but the rising edge
/// ignored loudness, so a quiet or pulsed alarm (smoke detector, alarm
/// clock) ended and re-began on alternate frames, re-firing the haptic,
/// the history entry and the watch tap each time.
struct HazardGate: Equatable {

    enum Transition: Equatable {
        /// Nothing changed.
        case none
        /// A hazard just started — fire haptics, log, notify.
        case began
        /// The banner should come down.
        case ended
    }

    private(set) var isActive = false

    mutating func update(isHazardSound: Bool) -> Transition {
        guard isHazardSound != isActive else { return .none }
        isActive = isHazardSound
        return isHazardSound ? .began : .ended
    }

    mutating func reset() {
        isActive = false
    }
}
