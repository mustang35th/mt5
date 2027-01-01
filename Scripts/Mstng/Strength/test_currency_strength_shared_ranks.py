"""Run the three MQL rank queries against SQLite with overlapping accounts."""

import re
import sqlite3
import unittest
from pathlib import Path


DAO = (Path(__file__).resolve().parents[3] / "Include/Mstng/Database/Dao/Strength"
       / "CurrencyStrengthResultDao.mqh").read_text(encoding="utf-8-sig")
SERVER = "OANDA-Japan MT5 Live"
METHODS = ("findLatestPairRanksAtOrBefore", "findAllRankPointsInRange", "findPairRankPointsInRange")


def query(method, shared):
    """Use the DAO SQL literals, including the chosen account predicate."""
    function = DAO.split("bool " + method + "(", 1)[1].split("SqliteLookup::prepare(", 1)[0]
    before, after = function.split("sql += this.buildRankSourceFilter(", 1)
    helper = DAO.split("string buildRankSourceFilter(", 1)[1].split("return sql;", 1)[0]
    strict, fallback = helper.split("string sql =", 1)
    predicate = fallback if shared else strict.split("return ", 1)[1]
    if shared and method == METHODS[0]:
        assert "fromSourceMode, true);" in after
        predicate = DAO.split("string buildLatestRankFilter()", 1)[1].split("return sql;", 1)[0]
    parts = (before.split("string sql =", 1)[1], predicate, after)
    return "".join(literal for part in parts for literal in re.findall(r'"([^"]*)"', part))


class SharedRanksTest(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(":memory:")
        self.addCleanup(self.db.close)
        self.db.executescript("""
            CREATE TABLE currency_strength_runs (
                id INTEGER PRIMARY KEY, m5_bar_time INTEGER, m5_bar_time_text TEXT,
                updated_at INTEGER, source_server TEXT, source_login INTEGER,
                calculation_version TEXT, source_mode TEXT, is_complete INTEGER,
                UNIQUE(m5_bar_time, calculation_version, source_mode, source_server, source_login)
            );
            CREATE TABLE currency_strength_results (
                run_id INTEGER, currency_name TEXT, long_medium_term_average_rank INTEGER,
                medium_short_term_average_rank INTEGER, UNIQUE(run_id, currency_name)
            );
        """)

    def add(self, run, bar, login, updated=1, server=SERVER, version="weighted", mode="LIVE", complete=1):
        self.db.execute("INSERT INTO currency_strength_runs VALUES(?,?,?,?,?,?,?,?,?)",
                        (run, bar, str(bar), updated, server, login, version, mode, complete))
        self.db.executemany("INSERT INTO currency_strength_results VALUES(?,?,?,?)",
                            [(run, name, i, 9 - i) for i, name in enumerate(
                                ("USD", "JPY", "EUR", "GBP", "AUD", "NZD", "CAD", "CHF"), 1)])

    def check_runs(self, expected, login=11, server=SERVER, mode="LIVE", limit=10, shared=True):
        scope = ("weighted", mode, server, login)
        pair = ("USD", "JPY")
        interval = (300, 900) + scope + (limit,)
        params = (pair + (900,) + scope, interval, pair + interval)
        for method, bindings in zip(METHODS, params):
            with self.subTest(method=method, login=login, server=server):
                rows = self.db.execute(query(method, shared), bindings).fetchall()
                ids = expected[-1:] if method == METHODS[0] else expected[:limit]
                self.assertEqual(ids, [row[0] for row in rows])

    def test_own_account_first_per_bar_then_updated_at_and_id_before_limit(self):
        self.add(1, 300, 11)
        self.add(2, 300, 22, updated=10)
        self.add(3, 600, 22, updated=5)
        self.add(4, 600, 33, updated=4)
        self.add(5, 900, 22)
        self.add(6, 900, 33)
        self.check_runs([1, 3, 6])
        self.check_runs([1, 3, 6], limit=2)
        self.check_runs([2, 3, 5], login=22)
        self.check_runs([2, 3, 6], login=44)

    def test_isolation_and_incomplete_snapshot(self):
        self.add(1, 300, 22, complete=0)
        self.add(2, 300, 22, server="other")
        self.add(3, 300, 22, version="uniform")
        self.add(4, 300, 22, mode="TESTER")
        self.add(5, 600, 0)
        self.add(6, 1200, 22)
        self.check_runs([])
        self.check_runs([4], mode="TESTER")
        self.add(7, 600, 11, complete=0)
        self.add(8, 600, 22)
        self.check_runs([8])

    def test_unshared_server_uses_exact_login(self):
        self.assertIn(f'fromSourceServer != "{SERVER}"', DAO)
        self.assertIn("fromSourceLogin <= 0", DAO)
        self.assertIn('fromSourceMode != "LIVE" && fromSourceMode != "TESTER"', DAO)
        self.add(1, 300, 22, server="other")
        self.add(2, 600, 11, server="other")
        self.check_runs([2], server="other", shared=False)
        self.check_runs([], login=0, server="other", shared=False)


if __name__ == "__main__":
    unittest.main()
