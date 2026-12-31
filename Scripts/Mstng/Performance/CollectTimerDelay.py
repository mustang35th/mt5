"""Read the MT5 journal incrementally and correlate LIVE fallback, timer probes and saved alerts."""
import argparse
import csv
import json
import re
import sqlite3
import time
from collections import Counter, defaultdict
from contextlib import closing
from datetime import datetime, timedelta
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
DATABASE = ROOT.parent.parent / "Common/Files/mstng-zigzag-elliot-alert.sqlite"
ATTEMPTS = "regular regularUs fallback fallbackUs processed expired waiting retry preparing".split()
REGULAR_RESULTS = "regularProcessed regularExpired regularWaiting regularRetry regularPreparing".split()
EVENT = re.compile(r"\b(PROBE_(?:START|WINDOW|GAP|STOP|ERROR)|EVENT_TIMING|TIMING|BAR_PENDING|BAR_DECISION|CALCULATE_FALLBACK)\b")
SOURCE = re.compile(r"(ZigZagElliot|TimerDelayMonitor) \(([^,]+),([^)]+)\)")
FIELDS = re.compile(r"\b(\w+)=([^\s)]+)")
KEYS = set(ATTEMPTS + REGULAR_RESULTS + ("chart intervalMs calls meanUs maxUs handlerMaxUs gaps calculate calculateMaxUs tickMs gapUs "
                       "gapCount gapMs gapAgeMs pendingBars skippedBars state result analysisOverdueMs error "
                       "firstSeenBy barAgeSec rankWaits refreshWaits correctionWaits expiryReason").split())


def journal(path, offsets):
    """Consume complete UTF-16LE lines only. Include late writes to yesterday's journal."""
    if not path.is_file():
        return
    with path.open("rb") as file:
        pos = offsets.get(path, 0)
        if file.seek(0, 2) < pos:
            pos = 0
        file.seek(pos)
        raw = file.read()
    # MT5 can output surrogate pairs. Position the byte cursor on an aligned newline.
    stop = raw.rfind(b"\n\x00")
    while stop >= 0 and stop % 2:
        stop = raw.rfind(b"\n\x00", 0, stop)
    if stop < 0:
        return
    offsets[path] = pos + stop + 2
    for line in raw[:stop].decode("utf-16-le", errors="replace").splitlines():
        parts = line.split("\t", 4)
        if len(parts) == 5:
            yield parts[2], parts[3], parts[4]


def alert_files(base, first_year):
    """Include late writes to older DBs without using the PC clock as the server year."""
    if base.is_file():
        yield 0, base
    if first_year:
        for directory in sorted(base.parent.glob("[0-9][0-9][0-9][0-9]")):
            year = int(directory.name)
            path = directory / base.name
            if first_year <= year <= 3000 and path.is_file():
                yield year, path


def read_alerts(path, after):
    """Use an ID range on a read-only connection. Never read account credentials or payloads."""
    with closing(sqlite3.connect(path.as_uri() + "?mode=ro", uri=True, timeout=0.25)) as db:
        db.execute("PRAGMA query_only=ON")
        top = db.execute("SELECT IFNULL(MAX(id),0) FROM zigzag_elliot_alerts").fetchone()[0]
        if after is None:
            return top, []
        if top < after:
            raise ValueError("alert ID sequence changed")
        rows = db.execute("""
            SELECT a.id,r.source_chart_id,a.symbol_name,a.time_frame_text,a.current_bar_time,a.side
            FROM zigzag_elliot_alerts a JOIN zigzag_elliot_alert_runs r ON r.id=a.run_id
            WHERE a.id>? AND a.id<=? AND r.source_mode='LIVE' AND r.program_name='ZigZagElliot'
              AND a.is_alert=1 ORDER BY a.id""", (after, top)).fetchall()
        return top, rows


class Summary:
    def __init__(self, first_year=2027, after_ids=None):
        self.charts = defaultdict(Counter)
        self.expiry_reasons = defaultdict(Counter)
        self.last = {}
        self.probes = {}
        self.chart_ids = set()
        self.saved = Counter()
        self.mail = Counter()
        self.offsets = {}
        self.first_year = first_year
        self.db_ids = dict(after_ids or {})
        self.baselines = self.db_ids.copy()
        self.discovered = set()
        self.polled = False
        self.db_error = "not initialized"
        self.db_since = None

    def parse(self, terminal, stamp, tag, msg):
        source = SOURCE.fullmatch(tag)
        if not source:
            return
        program, symbol, frame = source.groups()
        key = f"{terminal}/{symbol}/{frame}"
        match = EVENT.search(msg)
        if program == "ZigZagElliot" and "Mail::sendMail isSendMail = true" in msg:
            # An enabled request is observable, delivery is not. Time bucket is a candidate only.
            minutes = {"M1": 1, "M5": 5}.get(frame)
            if minutes:
                bucket = stamp.replace(minute=stamp.minute//minutes*minutes, second=0, microsecond=0)
                self.mail[key, bucket.isoformat()] += 1
            return key, "MAIL_REQUEST", {}
        if not match:
            return
        kind = match[1]
        values = {k: v for k, v in FIELDS.findall(msg) if k in KEYS}
        for field, value in re.findall(r"\b(currentSrv|firstSeenSrv|firstAnalysisSrv|decisionSrv)=([\d.]+ [\d:]+|-)", msg):
            values[field] = value
        if program == "TimerDelayMonitor":
            if not kind.startswith("PROBE_"):
                return
            key += "/" + values.get("chart", "?") + "/" + values.get("intervalMs", "?")
            target = self.probes.setdefault(key, {"windows": 0, "gaps": 0, "maxUs": 0, "calculations": 0})
            target.update(last=stamp.isoformat(), status=kind)
            if kind == "PROBE_WINDOW":
                target["windows"] += 1
                target["calculations"] += int(values["calculate"])
            if kind == "PROBE_GAP":
                target["gaps"] += 1
            target["maxUs"] = max(target["maxUs"], int(values.get("maxUs", values.get("gapUs", 0))))
        elif terminal == "Codex":
            counts = self.charts[key]
            self.last[key] = stamp.isoformat()
            if kind == "TIMING":
                if not all(k in values for k in ATTEMPTS) or "chart" not in values:
                    counts["legacyWindows"] += 1
                    return
                self.chart_ids.add((int(values["chart"]), symbol, frame))
                counts["windows"] += 1
                counts.update({k: int(values[k]) for k in ATTEMPTS})
                if all(k in values for k in REGULAR_RESULTS):
                    counts["regularResultWindows"] += 1
                    counts.update({k: int(values[k]) for k in REGULAR_RESULTS})
            elif kind == "EVENT_TIMING":
                if "gapCount" not in values:
                    return
                counts["timerGaps"] += int(values["gapCount"])
            elif kind == "BAR_PENDING":
                counts["pendingEvents"] += 1
            elif kind == "BAR_DECISION":
                skipped = int(values["skippedBars"])
                counts["unknown"] += int(skipped < 0)
                counts["skippedBars"] += max(0, skipped)
                counts["allExpired"] += int(values["result"] == "EXPIRED")
                if values["result"] == "EXPIRED" and "expiryReason" in values:
                    self.expiry_reasons[key][values["expiryReason"]] += 1
            elif kind == "CALCULATE_FALLBACK":
                counts["fallbackLogs"] += 1
        else:
            return
        return key, kind, values

    def update_db(self):
        errors = []
        files = dict(alert_files(DATABASE, self.first_year))
        if not files:
            errors.append("Alert DB not found")
        for year in (self.discovered | self.db_ids.keys()) - files.keys():
            errors.append(f"{year}: Alert DB unavailable")
        for year, path in files.items():
            # Files present on the first poll start at MAX(id). A newly created DB starts at 1.
            if year not in self.discovered and self.polled:
                self.db_ids.setdefault(year, 0)
            self.discovered.add(year)
            try:
                top, rows = read_alerts(path, self.db_ids.get(year))
            except (sqlite3.Error, ValueError) as error:
                errors.append(f"{year}: {error}")
                continue

            self.baselines.setdefault(year, self.db_ids.get(year, top))
            self.db_ids[year] = top
            for _, chart, symbol, frame, bar, side in rows:
                self.saved[chart, symbol, frame, bar, side] += 1
        self.polled = True
        if self.db_since is None:
            self.db_since = datetime.now().isoformat()
        self.db_error = " / ".join(errors) or None

    def report(self):
        charts = {}
        for key, c in self.charts.items():
            metrics = dict(c)
            for group in ("regular", "fallback"):
                metrics[group+"MeanMs"] = round(c[group+"Us"]/1000/c[group], 3) if c[group] else None
            metrics["last"] = self.last[key]
            if key in self.expiry_reasons:
                metrics["expiryReasons"] = dict(self.expiry_reasons[key])
            charts[key] = metrics
        duplicates = {str(key): n for key, n in self.saved.items() if key[:3] in self.chart_ids and n > 1}
        return dict(charts=charts, probes=self.probes, dbError=self.db_error, dbSince=self.db_since,
                    dbBaselines=self.baselines, dbLastIds=self.db_ids,
                    savedAlerts=sum(n for k, n in self.saved.items() if k[:3] in self.chart_ids),
                    duplicateDbCandidates=duplicates, mailRequests=sum(self.mail.values()),
                    duplicateMailCandidates={str(k): n for k, n in self.mail.items() if n > 1})


def collect(out, start, end, control, after_id=None, first_year=2027, after_ids=None):
    sources = {"Codex": ROOT / "Logs"}
    if control:
        sources["Control"] = control
    cursors = dict(after_ids or {})
    if after_id is not None:
        cursors[0] = after_id
    stats = Summary(first_year, cursors)
    if cursors:
        stats.db_since = start.isoformat()
    stats.update_db()
    errors = {}
    next_day = start.date()
    while True:
        now = datetime.now()
        events = defaultdict(list)
        for label, logs in sources.items():
            for offset in range((now.date() - next_day).days+1):
                day = next_day + timedelta(days=offset)
                path = logs / (day.strftime("%Y%m%d") + ".log")
                try:
                    for clock, tag, msg in journal(path, stats.offsets):
                        try:
                            stamp = datetime.fromisoformat(f"{day}T{clock}")
                            if not start <= stamp < end:
                                continue
                            event = stats.parse(label, stamp, tag, msg)
                        except (ValueError, KeyError, OverflowError):
                            errors["malformed"] = errors.get("malformed", 0) + 1
                            continue
                        if event:
                            key, kind, values = event
                            events[day].append([stamp.isoformat(), key, kind, json.dumps(values, ensure_ascii=False)])
                    errors.pop(label, None)
                except OSError as error:
                    errors[label] = str(error)
        next_day = max(start.date(), now.date() - timedelta(days=1))
        for day, batch in events.items():
            file = out / f"events-{day:%Y%m%d}.csv"
            new = not file.exists()
            with file.open("a", encoding="utf-8-sig", newline="") as stream:
                writer = csv.writer(stream)
                if new:
                    writer.writerow(["localTime", "chart", "event", "metrics"])
                writer.writerows(batch)
        if now <= end:
            stats.update_db()
        # 読取対象の最終時刻は固定し、MT5がログをファイルに反映するまで待つ。
        finished = now >= end + timedelta(seconds=120) or (out/"STOP").exists()
        output = dict(start=start.isoformat(), end=end.isoformat(), updated=now.isoformat(),
                      finished=finished, errors=errors, dbBaseline=stats.baselines.get(0), **stats.report())
        tmp = out/"summary.tmp"
        tmp.write_text(json.dumps(output, indent=2, ensure_ascii=False), encoding="utf-8")
        for attempt in range(5):
            try:
                tmp.replace(out/"summary.json")
                break
            except PermissionError:
                if attempt == 4:
                    errors["summary"] = "summary.json is open by another program"
                time.sleep(0.2)
        if finished:
            return
        time.sleep(min(15, max(0.1, (end+timedelta(seconds=120)-datetime.now()).total_seconds())))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=Path)
    parser.add_argument("--control", type=Path)
    parser.add_argument("--start", type=datetime.fromisoformat)
    parser.add_argument("--after-id", type=int)
    parser.add_argument("--first-year", type=int, default=2027, help="First server year in a subfolder, 0 for fixed DB")
    parser.add_argument("--after-year", type=int, nargs=2, action="append", metavar=("YEAR", "ID"),
                        help="Resume an annual DB after ID, repeat for each annual DB")
    parser.add_argument("--seconds", type=int, default=72*3600)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    if (args.output/"summary.json").exists() or any(args.output.glob("events-*.csv")):
        parser.error("Use a new measurement directory.")
    if args.first_year != 0 and not 1970 <= args.first_year <= 3000:
        parser.error("--first-year must be 0 or 1970..3000")
    cursors = dict(args.after_year or [])
    if any(not args.first_year or not args.first_year <= y <= 3000 or n < 0 for y, n in cursors.items()):
        parser.error("invalid --after-year")
    if bool(args.start) != (args.after_id is not None or bool(cursors)):
        parser.error("--start requires --after-id or --after-year and vice versa")
    begin = args.start or datetime.now()
    collect(args.output, begin, begin+timedelta(seconds=args.seconds), args.control, args.after_id, args.first_year, cursors)
