"""Export one server calendar year of M5 observations and their linked corrections."""
import argparse
import calendar
import contextlib
from pathlib import Path
import re
import sqlite3
import tempfile


RUN = "zigzag_elliot_alert_runs"
OBS = "zigzag_elliot_observations"
FRAME = "zigzag_elliot_observation_timeframes"
QUALITY = "zigzag_elliot_observation_capture_metrics"
CRUN = "elliot_correction_runs"
CORR = "elliot_correction_observations"
LINK = "elliot_correction_observation_links"
DOUBLE = "elliot_correction_double_observations"


def attach_source(connection, path, alias):
    uri = path.resolve(strict=True).as_uri() + "?mode=ro"
    connection.execute(f"ATTACH DATABASE ? AS {alias}", (uri,))


def schema(connection, source, target, tables):
    """Copy the original column definitions and recreate indexes after loading."""
    seen = set()
    indexes = []
    for kind, name, table, sql in connection.execute(
        f"SELECT type,name,tbl_name,sql FROM {source}.sqlite_master "
        "WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite_%'"
    ):
        if table not in tables or kind not in ("table", "index") or not re.fullmatch(r"\w+", name):
            raise ValueError(f"Unsupported schema object {name}")
        prefix = re.match(r"CREATE (?:UNIQUE )?(?:TABLE|INDEX) ", sql, re.I)
        if not prefix or not sql[prefix.end():].startswith(name):
            raise ValueError(f"Unsupported schema definition {name}")
        statement = prefix.group() + target + "." + sql[prefix.end():]
        if kind == "table":
            connection.execute(statement)
            seen.add(table)
        else:
            indexes.append(statement)
    if seen != set(tables):
        raise ValueError(f"Missing tables {set(tables) - seen}")
    for key in ("user_version", "application_id"):
        value = connection.execute(f"PRAGMA {source}.{key}").fetchone()[0]
        connection.execute(f"PRAGMA {target}.{key}={value}")
    return indexes


def split_year(observation, correction, year, output=None, common=True, source_name=None):
    """Preview by default. With output, publish a new YYYY directory below the chosen Files root."""
    if not 1970 <= year <= 9998 or observation.name.casefold() == correction.name.casefold():
        raise ValueError("Invalid year or identical database names")
    bounds = tuple(calendar.timegm((y, 1, 1, 0, 0, 0)) for y in (year, year + 1))
    source_name = source_name or observation.name
    with contextlib.ExitStack() as stack:
        if output is not None:
            destination = output / str(year)
            if destination.exists() or destination.is_symlink():
                raise FileExistsError(destination)
            stage = Path(stack.enter_context(tempfile.TemporaryDirectory(dir=output, prefix=".m5-")))
        con = stack.enter_context(contextlib.closing(sqlite3.connect(":memory:", uri=True)))
        con.execute("PRAGMA foreign_keys=ON")
        con.execute("PRAGMA trusted_schema=OFF")
        attach_source(con, correction, "c")
        attach_source(con, observation, "o")
        if output is not None:
            con.execute("ATTACH DATABASE ? AS dst", (str(stage / observation.name),))
            con.execute("ATTACH DATABASE ? AS fix", (str(stage / correction.name),))

        def scalar(sql, args=()):
            return con.execute(sql, args).fetchone()[0]

        con.execute("BEGIN")
        # Corrections commit after their source observations. Pin the correction view first.
        scalar(f"SELECT EXISTS(SELECT 1 FROM c.{LINK})")
        period = "anchor_bar_time >= ? AND anchor_bar_time < ?"
        count = scalar(f"SELECT count(*) FROM o.{OBS} WHERE {period}", bounds)
        if not count:
            raise ValueError(f"No observations for {year}")
        scope = (source_name, int(common))
        if scalar(f"SELECT EXISTS(SELECT 1 FROM c.{LINK})") and not scalar(
            f"SELECT EXISTS(SELECT 1 FROM c.{LINK} WHERE observation_database=? AND observation_common=?)", scope
        ):
            raise ValueError("Correction database does not reference the selected observation database")
        con.execute("CREATE TEMP TABLE selected(id INTEGER PRIMARY KEY)")
        con.execute(f"""INSERT INTO selected
            SELECT l.correction_id FROM c.{LINK} l
            LEFT JOIN c.{CORR} p ON p.id=l.correction_id
            LEFT JOIN o.{OBS} b ON b.id=l.observation_id
            WHERE l.observation_database=? AND l.observation_common=?
            AND ((p.bar_time>=? AND p.bar_time<?) OR (b.anchor_bar_time>=? AND b.anchor_bar_time<?))""",
                    scope + bounds + bounds)
        links = scalar("SELECT count(*) FROM selected")
        matches = scalar(f"""SELECT count(*) FROM selected s
            JOIN c.{LINK} l ON l.correction_id=s.id
            JOIN c.{CORR} p ON p.id=s.id
            JOIN c.{CRUN} k ON k.id=p.run_id
            JOIN o.{OBS} b ON b.id=l.observation_id AND b.run_id=l.observation_run_id
                AND b.snapshot_hash=l.snapshot_hash AND b.anchor_bar_time=p.bar_time
                AND b.symbol_name=p.symbol_name AND b.anchor_time_frame=p.time_frame
                AND b.source_mode=k.source_mode AND b.source_server=k.source_server
            JOIN o.{RUN} r ON r.id=b.run_id AND r.run_uid=l.observation_run_uid""")
        if matches != links:
            raise ValueError(f"Invalid correction links ({matches}/{links})")
        doubles = scalar(f"SELECT count(*) FROM c.{DOUBLE} WHERE correction_id IN selected")
        summary = dict(year=year, observations=count, corrections=links, doubles=doubles)
        if output is None:
            return summary

        indexes = schema(con, "o", "dst", (RUN, OBS, FRAME, QUALITY))
        indexes += schema(con, "c", "fix", (CRUN, CORR, LINK, DOUBLE))
        con.execute(f"INSERT INTO dst.{RUN} SELECT * FROM o.{RUN} WHERE id IN "
                    f"(SELECT run_id FROM o.{OBS} WHERE {period})", bounds)
        con.execute(f"INSERT INTO dst.{OBS} SELECT * FROM o.{OBS} WHERE {period}", bounds)
        for table in (FRAME, QUALITY):
            con.execute(f"INSERT INTO dst.{table} SELECT * FROM o.{table} WHERE observation_id IN "
                        f"(SELECT id FROM dst.{OBS})")
        con.execute(f"INSERT INTO fix.{CRUN} SELECT * FROM c.{CRUN} WHERE id IN "
                    f"(SELECT run_id FROM c.{CORR} WHERE id IN selected)")
        con.execute(f"INSERT INTO fix.{CORR} SELECT * FROM c.{CORR} WHERE id IN selected")
        for table in (LINK, DOUBLE):
            con.execute(f"INSERT INTO fix.{table} SELECT * FROM c.{table} WHERE correction_id IN selected")
        # The panel matches the relative Files path, including the year folder.
        con.execute(f"UPDATE fix.{LINK} SET observation_database=?", (f"{year}\\{observation.name}",))
        for statement in indexes:
            con.execute(statement)
        for table, expected in ((f"dst.{OBS}", count), (f"dst.{QUALITY}", count),
                                (f"dst.{FRAME}", count * 7), (f"fix.{CORR}", links),
                                (f"fix.{LINK}", links), (f"fix.{DOUBLE}", doubles)):
            if scalar(f"SELECT count(*) FROM {table}") != expected:
                raise ValueError(f"Unexpected row count in {table}")
        if scalar(f"SELECT EXISTS(SELECT 1 FROM dst.{FRAME} GROUP BY observation_id "
                  "HAVING count(*)!=7 OR count(DISTINCT time_frame)!=7)"):
            raise ValueError("Incomplete timeframe set")
        for alias in ("dst", "fix"):
            if con.execute(f"PRAGMA {alias}.foreign_key_check").fetchone() or scalar(
                f"PRAGMA {alias}.quick_check"
            ) != "ok":
                raise ValueError(f"Integrity check failed for {alias}")
        con.commit()
        con.close()
        if destination.exists():
            raise FileExistsError(destination)
        stage.rename(destination)
        return summary


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("observation", type=Path)
    parser.add_argument("correction", type=Path)
    parser.add_argument("year", type=int)
    parser.add_argument("--output", type=Path, help="Existing Files root. Omit for preview.")
    parser.add_argument("--local", action="store_true", help="Use non-Common observation links")
    parser.add_argument("--source-name", help="Original relative MT5 observation path if nested")
    args = parser.parse_args()
    print(split_year(args.observation, args.correction, args.year, args.output, not args.local, args.source_name))
