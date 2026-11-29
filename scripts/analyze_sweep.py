#!/usr/bin/env python3
"""Score a SoundCompass sweep trace: how well does the level difference
between the two channels track the direction of a fixed sound source?

The sweep (see sweep-measure.sh) has the person turn a full circle per
phase while a fixed source plays, so every trace row pairs the phone's yaw
with the raw ILD. For a usable cue, ILD follows A*sin(yaw + phase) + offset.
Per phase and per band this prints the fitted amplitude A, the scatter
around the fit, and their ratio: the number of distinguishable steps
between hard left and hard right is roughly 2*A/scatter.

Usage: analyze_sweep.py <trace.csv>     (standard library only)
       analyze_sweep.py --selftest
"""
import math
import random
import sys

NOISE_FLOOR = 0.003  # combined RMS, same as DirectionEstimator.noiseFloor


def parse(lines):
    """Return {phase: [(yaw_rad, {name: ild})]} for the two turn phases."""
    phases, phase, header = {}, None, None
    for line in lines:
        line = line.strip()
        if not line:
            continue
        if line.startswith("#"):
            if "MARK sweep-portrait" in line:
                phase = "portrait"
            elif "MARK sweep-landscape" in line or ("restart" in line and "orientation=landscape" in line):
                phase = "landscape"
            elif "MARK sweep-ready" in line:
                phase = None
            continue
        cells = line.split(",")
        if cells[0] == "t":
            header = cells
            continue
        if header is None or phase is None or len(cells) != len(header):
            continue
        row = dict(zip(header, cells))
        if float(row["leftRms"]) + float(row["rightRms"]) < NOISE_FLOOR:
            continue
        cues = {"Broadband": float(row["ildRaw"])}
        for part in filter(None, row.get("bandILD", "").split("|")):
            name, _, value = part.partition(":")
            cues[name] = float(value)
        phases.setdefault(phase, []).append((math.radians(float(row["yawDeg"])), cues))
    return phases


def solve3(m, v):
    """Gaussian elimination with partial pivoting for a 3x3 system."""
    a = [row[:] + [rhs] for row, rhs in zip(m, v)]
    for i in range(3):
        pivot = max(range(i, 3), key=lambda r: abs(a[r][i]))
        if abs(a[pivot][i]) < 1e-12:
            return None
        a[i], a[pivot] = a[pivot], a[i]
        for r in range(i + 1, 3):
            f = a[r][i] / a[i][i]
            a[r] = [x - f * y for x, y in zip(a[r], a[i])]
    out = [0.0] * 3
    for i in (2, 1, 0):
        out[i] = (a[i][3] - sum(a[i][j] * out[j] for j in range(i + 1, 3))) / a[i][i]
    return out


def fit(points):
    """Least-squares ild = a*sin(yaw) + b*cos(yaw) + c.
    Returns (amplitude, phase_deg, offset, scatter, r2) or None."""
    if len(points) < 20:
        return None
    basis = [(math.sin(y), math.cos(y), 1.0) for y, _ in points]
    m = [[sum(b[i] * b[j] for b in basis) for j in range(3)] for i in range(3)]
    v = [sum(b[i] * ild for b, (_, ild) in zip(basis, points)) for i in range(3)]
    coef = solve3(m, v)
    if coef is None:
        return None
    a, b, c = coef
    resid = [ild - (a * s + b * co + c) for (s, co, _), (_, ild) in zip(basis, points)]
    mean = sum(ild for _, ild in points) / len(points)
    ss_tot = sum((ild - mean) ** 2 for _, ild in points)
    ss_res = sum(r * r for r in resid)
    scatter = math.sqrt(ss_res / len(points))
    r2 = 1 - ss_res / ss_tot if ss_tot > 0 else 0.0
    return math.hypot(a, b), math.degrees(math.atan2(b, a)), c, scatter, r2


def report(phases, out=sys.stdout):
    if not phases:
        print("No sweep phases found (no '# MARK sweep-portrait' rows above the noise floor).", file=out)
        return 1
    for phase in ("portrait", "landscape"):
        rows = phases.get(phase)
        if not rows:
            print(f"\n{phase}: no rows", file=out)
            continue
        yaws = [y for y, _ in rows]
        span = math.degrees(max(yaws) - min(yaws))
        print(f"\n{phase}: {len(rows)} rows, yaw span {span:.0f} deg"
              + ("" if span >= 300 else "  (under 300: turn was incomplete, fit is less reliable)"), file=out)
        print(f"  {'band':<10} {'amplitude':>9} {'scatter':>8} {'A/scatter':>9} {'R2':>5} {'phase':>6} {'offset':>7}", file=out)
        for name in rows[0][1]:
            result = fit([(y, cues[name]) for y, cues in rows if name in cues])
            if result is None:
                print(f"  {name:<10} too few rows", file=out)
                continue
            amp, phase_deg, offset, scatter, r2 = result
            ratio = amp / scatter if scatter > 0 else float("inf")
            print(f"  {name:<10} {amp:>9.4f} {scatter:>8.4f} {ratio:>9.1f} {r2:>5.2f} {phase_deg:>6.0f} {offset:>+7.4f}", file=out)
    return 0


def selftest():
    random.seed(1)
    lines = ["# source=Back", "t,leftRms,rightRms,ildLeftRms,ildRightRms,ildRaw,lag,itdConf,rawDir,smoothDir,magnitude,yawDeg,bandILD",
             "# MARK sweep-portrait"]
    for i in range(350):
        yaw = i * 360 / 350
        ild = 0.2 * math.sin(math.radians(yaw)) + 0.01 + random.gauss(0, 0.02)
        lines.append(f"{i / 10:.2f},0.02,0.02,0.02,0.02,{ild:.4f},0,1.00,0,0,0.3,{yaw:.1f},Speech:{ild * 2:.4f}")
    lines.append("# restart (ILD band or capture orientation changed): source=Back orientation=landscapeRight")
    lines.append("1.00,0.02,0.02,0.02,0.02,0.5,0,1.00,0,0,0.3,10.0,Speech:0.5")
    phases = parse(lines)
    assert len(phases["portrait"]) == 350 and len(phases["landscape"]) == 1, {k: len(v) for k, v in phases.items()}
    amp, phase_deg, offset, scatter, r2 = fit([(y, c["Broadband"]) for y, c in phases["portrait"]])
    assert abs(amp - 0.2) < 0.02 and abs(offset - 0.01) < 0.005 and abs(scatter - 0.02) < 0.005 and abs(phase_deg) < 5, (amp, phase_deg, offset, scatter)
    amp2 = fit([(y, c["Speech"]) for y, c in phases["portrait"]])[0]
    assert abs(amp2 - 0.4) < 0.04, amp2
    print("selftest ok")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    if sys.argv[1] == "--selftest":
        selftest()
    else:
        with open(sys.argv[1], encoding="utf-8") as handle:
            sys.exit(report(parse(handle)))
