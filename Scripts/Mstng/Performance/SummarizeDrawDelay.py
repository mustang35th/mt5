"""ZigZagElliotの日次ログから描画再利用と複数チャートの遅延ピークを集計する。"""
import argparse
from collections import Counter
from pathlib import Path
import re


PEAK = re.compile(r"(\w+)\(count=\d+ maxMs=[\d.]+ ageMs=(\d+)\)")
CLOCK = re.compile(r"(\d\d):(\d\d):(\d\d)\.(\d{3})")
LEGACY_MARKER_MAX_KEYS = {"markerViewFailMax"}


def summarize_legacy_markers(message, counts):
    """旧版の保存マーカー計測を過去ログの集計キーにだけ反映する。"""
    positions = re.search(r"\bMarkerPos\(([^)]*)\)", message)
    if positions:
        counts["markerPositionPeaks"] += 1
        counts.update({"markerPeak_" + key: int(value) for key, value in re.findall(r"(\w+)=(\d+)", positions[1])})
    for key, value in re.findall(r"\b(markerCheckMs|drawProjectionMs)=([0-9]+(?:\.[0-9]+)?)", message):
        if float(value) >= 100:
            counts[key + "AtLeast100"] += 1


def clock_value(value):
    if not re.fullmatch(r"(?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d", value):
        raise argparse.ArgumentTypeError("HH:MM:SS を指定してください。")
    return value


def summarize(lines, tolerance=50, start=None, end=None):
    """ageMsで復元できる各区間の最大値だけを比較し、同じピークを一度だけ数える。"""
    peaks = []
    counts = Counter()
    for line in lines:
        parts = line.split("\t", 4)
        if len(parts) != 5 or not parts[3].startswith("ZigZagElliot ("):
            continue
        if (start and parts[2] < start) or (end and parts[2] >= end):
            continue
        message = parts[4]
        if " TIMING timerMs=" in message or message.startswith("TIMING timerMs="):
            buckets = re.search(r"\btimerBuckets=(\d+),(\d+),(\d+),(\d+),(\d+)\b", message)
            peak = re.search(r"\bwindowMaxMs=(\d+(?:\.\d+)?)\b", message)
            if peak:
                counts["windowMaxMs"] = max(counts["windowMaxMs"], float(peak[1]))
            work = re.search(r"\bWork\(([^)]*)\)", message)
            if work:
                for key, value in re.findall(r"(\w+)=(\d+)", work[1]):
                    if key.endswith(("MaxUs", "MaxMs")) or key in LEGACY_MARKER_MAX_KEYS or (
                            key.startswith("idle") and key.endswith(("Bars", "MaxBytes"))):
                        counts["work_" + key] = max(counts["work_" + key], int(value))
                    else:
                        counts["work_" + key] += int(value)
                build = re.search(r"\bbuildTime=(\d+)", message)
                if build:
                    counts["buildWindows_" + build[1]] += 1
            error = re.search(r"\bViewError\(field=(\w+) code=(-?\d+)\)", message)
            if error:
                # 失敗回数はWork側に保持する。ここでは区間ごとの最終エラーだけを数える。
                counts[f"viewErrorWindows_{error[1]}_{error[2]}"] += 1
            if buckets:
                samples = list(map(int, buckets.groups()))
                counts["timerSamples"] += sum(samples)
                counts["timerAtLeast100"] += sum(samples[2:])
                counts["timerAtLeast500"] += sum(samples[3:])
                counts["timerAtLeast1000"] += samples[4]
            continue
        if "EVENT_TIMING " in message:
            # 60秒ごとの最長タイマーの内訳。chartMsへの重複加算を避ける。
            chart_detail = re.search(r"\bChartChangeDetail\(([^)]*)\)", message)
            if chart_detail:
                counts["chartChangePeaks"] += 1
                for key, value in re.findall(r"(\w+)Ms=(\d+(?:\.\d+)?)", chart_detail[1]):
                    counts["chartPeak_" + key + "Us"] += round(1000 * float(value))
            continue
        if "M5_OBS_CLICK " in message:
            counts["observationClicks"] += 1
            for key, value in re.findall(r"\b(totalMs|dbMs|strengthMs|selectMs|drawMs)=([0-9]+(?:\.[0-9]+)?)", message):
                if float(value) >= 100:
                    counts["click_" + key + "AtLeast100"] += 1
            continue
        if "M5_OBS_TIMING " in message:
            counts["observationSamples"] += 1
            if "MarkerPos(" in message or "markerCheckMs=" in message or "drawProjectionMs=" in message:
                summarize_legacy_markers(message, counts)
            for key, value in re.findall(r"\b(firstBarMs|dbMs|drawMs)=([0-9]+(?:\.[0-9]+)?)", message):
                if float(value) >= 100:
                    counts[key + "AtLeast100"] += 1
            continue
        if "DRAW_SYNC " in message:
            peak = re.search(r"SyncPeak\(api=(\w+) us=(\d+)", message)
            if peak and int(peak[2]) >= 1_000_000:
                counts["syncPeakAtLeast1000"] += 1
                counts["syncPeakAtLeast1000_" + peak[1]] += 1
            for detail in re.findall(r"\b(?:FrameMiss|DrawBudget|ViewChange)\(([^)]*)\)", message):
                counts.update({key: int(value) for key, value in re.findall(r"(\w+)=(\d+)", detail)})
            for owner, calls, elapsed in re.findall(r"\bFind(\w+)\(count=(\d+) totalUs=(\d+)\)", message):
                counts["find" + owner + "Calls"] += int(calls)
                counts["find" + owner + "Us"] += int(elapsed)
            counts["syncWindows"] += 1
            for api, total in re.findall(r"\b(ChartTimePriceToXY|ChartXYToTimePrice|ObjectFind)\(count=(\d+)", message):
                counts[api + "Calls"] += int(total)
            reuse = re.search(r"DrawReuse\(([^)]*)\)", message)
            if reuse:
                counts["reuseWindows"] += 1
                counts.update({key: int(value) for key, value in re.findall(r"(\w+)=(\d+)", reuse[1])})
            continue
        clock = CLOCK.fullmatch(parts[2])
        if "SLOW_TIMING " not in message or not clock:
            continue
        hour, minute, second, ms = map(int, clock.groups())
        # 旧版との比較は同じ集計窓のピークだけを使用する。全呼び出し回数とは区別する。
        slow_bid = re.search(r"\bBidAsk\(count=\d+ maxMs=([\d.]+)", message)
        if slow_bid and float(slow_bid[1]) >= 1000:
            counts["bidAskPeakAtLeast1000"] += 1
            find = re.search(r"BidAskDetail\([^)]*\bfindUs=(\d+)", message)
            if find and int(find[1]) >= 1_000_000:
                counts["bidAskFindAtLeast1000"] += 1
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
    counts["sharedTimerGapPeaks"] = sum(peaks[i][2] == "TimerGap" for i in shared)
    counts["peaks"] = len(peaks)
    counts["sharedPeaks"] = len(shared)
    if peaks:
        counts["sharedPeakPercent"] = round(100 * len(shared) / len(peaks), 2)
    if counts["timerSamples"]:
        for key in ("timerAtLeast100", "timerAtLeast500", "timerAtLeast1000"):
            counts[key + "Percent"] = round(100 * counts[key] / counts["timerSamples"], 4)
    if counts["frameChecks"]:
        counts["frameHitPercent"] = round(100 * counts["frameHits"] / counts["frameChecks"], 2)
    return counts


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("journal", type=Path, help="MT5の日次ログ（UTF-16LE）")
    parser.add_argument("--tolerance-ms", type=int, default=50)
    parser.add_argument("--start", type=clock_value, help="ログ出力時刻の開始（HH:MM:SS、含む）")
    parser.add_argument("--end", type=clock_value, help="ログ出力時刻の終了（HH:MM:SS、含まない）")
    args = parser.parse_args()
    if args.start and args.end and args.start >= args.end:
        parser.error("--start must be earlier than --end")
    if args.tolerance_ms < 0:
        parser.error("--tolerance-ms must be non-negative")
    with args.journal.open(encoding="utf-16-le", errors="replace") as journal:
        for name, value in summarize(journal, args.tolerance_ms, args.start, args.end).items():
            print(f"{name}={value}")
