"""ZigZagElliotの日次ログから描画再利用と複数チャートの遅延ピークを集計する。"""
import argparse
from collections import Counter
from pathlib import Path
import re


PEAK = re.compile(r"(\w+)\(count=\d+ maxMs=[\d.]+ ageMs=(\d+)\)")
CLOCK = re.compile(r"(\d\d):(\d\d):(\d\d)\.(\d{3})")


def summarize(lines, tolerance=50):
    """ageMsで復元できる各区間の最大値だけを比較し、同じピークを一度だけ数える。"""
    peaks = []
    counts = Counter()
    for line in lines:
        parts = line.split("\t", 4)
        if len(parts) != 5 or not parts[3].startswith("ZigZagElliot ("):
            continue
        message = parts[4]
        if "M5_OBS_TIMING " in message:
            counts["observationSamples"] += 1
            for key, value in re.findall(r"\b(firstBarMs|markerCheckMs|dbMs|drawMs)=([0-9]+(?:\.[0-9]+)?)", message):
                if float(value) >= 100:
                    counts[key + "AtLeast100"] += 1
            continue
        if "DRAW_SYNC " in message:
            counts["syncWindows"] += 1
            reuse = re.search(r"DrawReuse\(([^)]*)\)", message)
            if reuse:
                counts["reuseWindows"] += 1
                counts.update({key: int(value) for key, value in re.findall(r"(\w+)=(\d+)", reuse[1])})
            continue
        clock = CLOCK.fullmatch(parts[2])
        if "SLOW_TIMING " not in message or not clock:
            continue
        hour, minute, second, ms = map(int, clock.groups())
        logged = ((hour * 60 + minute) * 60 + second) * 1000 + ms
        chart = re.search(r"\bchart=(\d+)", message)
        for stage, age in PEAK.findall(message):
            peaks.append((logged - int(age), chart[1] if chart else parts[3], stage))

    peaks.sort()
    shared = set()
    for index, (tick, chart, _) in enumerate(peaks):
        for other in range(index + 1, len(peaks)):
            if peaks[other][0] - tick > tolerance:
                break
            if peaks[other][1] != chart:
                shared.update((index, other))
    counts["peaks"] = len(peaks)
    counts["sharedPeaks"] = len(shared)
    if peaks:
        counts["sharedPeakPercent"] = round(100 * len(shared) / len(peaks), 2)
    if counts["frameChecks"]:
        counts["frameHitPercent"] = round(100 * counts["frameHits"] / counts["frameChecks"], 2)
    return counts


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("journal", type=Path, help="MT5の日次ログ（UTF-16LE）")
    parser.add_argument("--tolerance-ms", type=int, default=50)
    args = parser.parse_args()
    if args.tolerance_ms < 0:
        parser.error("--tolerance-ms must be non-negative")
    with args.journal.open(encoding="utf-16-le", errors="replace") as journal:
        for name, value in summarize(journal, args.tolerance_ms).items():
            print(f"{name}={value}")
