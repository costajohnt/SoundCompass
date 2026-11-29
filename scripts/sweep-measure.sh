#!/bin/bash
# Run the guided sweep measurement on a connected, unlocked iPhone.
#
# Launches SoundCompass with `-soundcompass.sweep YES` and plays steady
# noise from this Mac's left speaker for the length of the run. The app
# shows the instructions (unplug, stand back, turn one full circle twice)
# and saves the trace as Documents/sweep-<time>.csv.
#
# Afterwards, with the phone plugged back in:
#   xcrun devicectl device info files --device <udid> --domain-type appDataContainer \
#     --domain-identifier <bundle-id> --subdirectory Documents
#   xcrun devicectl device copy from --device <udid> --domain-type appDataContainer \
#     --domain-identifier <bundle-id> --source Documents/sweep-<time>.csv --destination <dir>/sweep.csv
#   python3 scripts/analyze_sweep.py <dir>/sweep.csv
#
# Usage: scripts/sweep-measure.sh <device-udid> [bundle-id] [volume 0-100]
set -euo pipefail

DEVICE="${1:?usage: sweep-measure.sh <device-udid> [bundle-id] [volume 0-100]}"
BUNDLE="${2:-com.costajohnt.soundcompass}"
VOLUME="${3:-70}"
NOISE="${TMPDIR:-/tmp}/soundcompass-sweep-noise.wav"

if [ ! -f "$NOISE" ]; then
  # 110 s of white noise, left channel only so the source is one speaker.
  python3 - "$NOISE" <<'EOF'
import array, os, sys, wave
n = 44100 * 110
left = array.array("h", os.urandom(2 * n))
stereo = array.array("h", bytes(4 * n))
stereo[0::2] = array.array("h", (sample >> 2 for sample in left))
with wave.open(sys.argv[1], "wb") as out:
    out.setnchannels(2)
    out.setsampwidth(2)
    out.setframerate(44100)
    out.writeframes(stereo.tobytes())
EOF
fi

previous_volume=$(osascript -e 'output volume of (get volume settings)')
restore_volume() { osascript -e "set volume output volume $previous_volume" >/dev/null; }
trap restore_volume EXIT
osascript -e "set volume output volume $VOLUME" >/dev/null

xcrun devicectl device process launch --terminate-existing --device "$DEVICE" "$BUNDLE" -soundcompass.sweep YES
echo "Sweep started on the phone; playing noise for 110 s."
afplay "$NOISE"
echo "Done. Plug the phone back in and pull Documents/sweep-<time>.csv."
