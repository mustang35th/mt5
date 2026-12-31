"""Regression checks for the LIVE timing journal and read-only alert counts."""
from datetime import datetime
from pathlib import Path
import sqlite3
import tempfile
import unittest
from unittest.mock import patch

from CollectTimerDelay import Summary, journal, read_alerts


class TimingTest(unittest.TestCase):
    def setUp(self):
        self.stats = Summary()
        self.stamp = datetime(2026, 12, 15, 12, 1, 0)
        self.tag = "ZigZagElliot (GBPUSD,M1)"

    def event(self, line):
        return self.stats.parse("Codex", self.stamp, self.tag, line)

    def test_windows_and_skipped(self):
        self.event("EVENT_TIMING gapCount=3 gapMs=7020 pendingBars=2")
        self.event("CALCULATE_FALLBACK currentSrv=2026.12.15 09:49:00 gapMs=5203 state=新しい足")
        self.event("TIMING timerMs=12 chart=12 regular=3 regularUs=3000 fallback=2 fallbackUs=8000 "
                   "processed=1 expired=0 waiting=1 retry=0 preparing=0")
        self.event("BAR_PENDING currentSrv=2026.12.15 09:49:00 pendingBars=2")
        self.event("BAR_DECISION skippedBars=1 result=PROCESSED")
        self.event("BAR_DECISION skippedBars=-1 result=EXPIRED")
        chart = self.stats.report()["charts"]["Codex/GBPUSD/M1"]
        self.assertEqual((chart["fallbackLogs"], chart["fallback"], chart["processed"]), (1, 2, 1))
        self.assertEqual((chart["unknown"], chart["skippedBars"], chart["allExpired"]), (1, 1, 1))
        self.assertEqual((chart["timerGaps"], chart["regularMeanMs"], chart["fallbackMeanMs"]), (3, 1, 4))

    def test_mixed_attempt_windows(self):
        window = ("TIMING chart=12 regular=2 regularUs=30 fallback=1 fallbackUs=10 "
                  "processed=1 expired=0 waiting=0 retry=0 preparing=0")
        self.event(window)
        self.event(window + " regularProcessed=1 regularExpired=1 regularWaiting=0 regularRetry=0 regularPreparing=0")
        chart = self.stats.report()["charts"]["Codex/GBPUSD/M1"]
        self.assertEqual((chart["windows"], chart["regularResultWindows"]), (2, 1))
        self.assertEqual((chart["regularProcessed"], chart["regularExpired"], chart["processed"]), (1, 1, 2))

    def test_m1_expiry_details_and_legacy_events(self):
        self.event("BAR_DECISION skippedBars=0 result=EXPIRED")
        _, _, values = self.event(
            "BAR_DECISION currentSrv=2026.12.16 00:01:00 pendingBars=1 skippedBars=0 result=EXPIRED "
            "firstSeenSrv=2026.12.16 00:01:57 firstSeenBy=CALCULATE firstAnalysisSrv=2026.12.16 00:02:02 "
            "decisionSrv=2026.12.16 00:02:03 barAgeSec=63 rankWaits=0 refreshWaits=0 correctionWaits=0 "
            "expiryReason=初回分析開始時")
        self.assertEqual(values["firstSeenSrv"], "2026.12.16 00:01:57")
        self.assertEqual(values["firstAnalysisSrv"], "2026.12.16 00:02:02")
        self.assertEqual(values["decisionSrv"], "2026.12.16 00:02:03")
        self.assertEqual(values["barAgeSec"], "63")
        self.assertEqual(values["firstSeenBy"], "CALCULATE")
        self.assertEqual([values[k] for k in ("rankWaits", "refreshWaits", "correctionWaits")], ["0"] * 3)
        chart = self.stats.report()["charts"]["Codex/GBPUSD/M1"]
        self.assertEqual(chart["allExpired"], 2)
        self.assertEqual(chart["expiryReasons"], {"初回分析開始時": 1})

    def test_independent_timers(self):
        for ms in (100, 1000):
            for event in ("PROBE_GAP gapUs=5001000", "PROBE_WINDOW gaps=1 maxUs=5001000 calculate=23"):
                self.stats.parse("Control", self.stamp, "TimerDelayMonitor (EURUSD,M1)",
                                 f"{event} chart=13 intervalMs={ms}")
        self.assertEqual(len(self.stats.probes), 2)
        for values in self.stats.probes.values():
            self.assertEqual((values["windows"], values["gaps"], values["calculations"]), (1, 1, 23))

    def test_duplicate_candidates_and_exclusions(self):
        self.event("Mail::sendMail isSendMail = false")
        self.event("Mail::sendMail isSendMail = true")
        self.event("Mail::sendMail isSendMail = true")
        self.stats.chart_ids.add((12, "GBPUSD", "M1"))
        self.stats.saved[12, "GBPUSD", "M1", 100, "BUY"] = 2
        self.stats.saved[13, "GBPUSD", "M1", 100, "BUY"] = 2
        report = self.stats.report()
        self.assertEqual((report["mailRequests"], report["savedAlerts"]), (2, 2))
        self.assertEqual(len(report["duplicateMailCandidates"]), 1)
        self.assertEqual(len(report["duplicateDbCandidates"]), 1)

    def test_incremental_read_only(self):
        with tempfile.TemporaryDirectory() as directory:
            file = Path(directory) / "alerts.sqlite"
            db = sqlite3.connect(file)
            db.executescript("""
                CREATE TABLE zigzag_elliot_alert_runs(id,source_chart_id,source_mode,program_name);
                CREATE TABLE zigzag_elliot_alerts(id,run_id,symbol_name,time_frame_text,current_bar_time,side,is_alert);
                INSERT INTO zigzag_elliot_alert_runs VALUES (1,12,'LIVE','ZigZagElliot'),(2,13,'TESTER','ZigZagElliot');
                INSERT INTO zigzag_elliot_alerts VALUES
                (1,1,'GBPUSD','M1',100,'BUY',1),(2,1,'GBPUSD','M1',160,'BUY',1),
                (3,2,'GBPUSD','M1',160,'BUY',1),(4,1,'GBPUSD','M1',160,'BUY',0);
            """)
            db.close()
            self.assertEqual(read_alerts(file, None), (4, []))
            self.assertEqual(read_alerts(file, 1), (4, [(2, 12, "GBPUSD", "M1", 160, "BUY")]))
            self.assertEqual(read_alerts(file, 4), (4, []))

    def test_yearly_cursors_include_new_file_and_late_writes(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory) / "alerts.sqlite"
            annual = base.parent / "2027" / base.name
            annual.parent.mkdir()

            def insert(path, alert_id, bar):
                db = sqlite3.connect(path)
                try:
                    db.executescript("""
                        CREATE TABLE IF NOT EXISTS zigzag_elliot_alert_runs(id PRIMARY KEY,source_chart_id,source_mode,program_name);
                        CREATE TABLE IF NOT EXISTS zigzag_elliot_alerts(id,run_id,symbol_name,time_frame_text,current_bar_time,side,is_alert);
                        INSERT OR IGNORE INTO zigzag_elliot_alert_runs VALUES(1,12,'LIVE','ZigZagElliot');
                    """)
                    db.execute("INSERT INTO zigzag_elliot_alerts VALUES(?,1,'GBPUSD','M1',?,'BUY',1)", (alert_id, bar))
                    db.commit()
                finally:
                    db.close()

            with patch("CollectTimerDelay.DATABASE", base):
                insert(base, 1, 100)
                self.stats.update_db()
                insert(annual, 1, 220)
                insert(base, 2, 160)
                self.stats.update_db()
                self.stats.update_db()
                self.assertEqual(self.stats.db_ids, {0: 2, 2027: 1})
                self.assertEqual(self.stats.baselines, {0: 1, 2027: 0})
                self.assertEqual(sum(self.stats.saved.values()), 2)
                resumed = Summary(after_ids={0: 2, 2027: 0})
                resumed.update_db()
                self.assertEqual(sum(resumed.saved.values()), 1)
                fixed = Summary(first_year=0)
                fixed.update_db()
                self.assertEqual(fixed.db_ids, {0: 2})

    def test_split_journal_line(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "day.log"
            offsets = {}
            entry = "AB\t0\t10:00:00.123\tTest\t日本語▲\r\n".encode("utf-16-le")
            path.write_bytes(entry+entry[:-1])
            self.assertEqual(len(list(journal(path, offsets))), 1)
            with path.open("ab") as stream:
                stream.write(entry[-1:])
            self.assertEqual(list(journal(path, offsets)), [("10:00:00.123", "Test", "日本語▲")])
            self.assertEqual(list(journal(path, offsets)), [])


if __name__ == "__main__":
    unittest.main()
