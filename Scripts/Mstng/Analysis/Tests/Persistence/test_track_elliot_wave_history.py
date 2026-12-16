"""Check observed completion, repaint handling and gaps in H1 wave histories."""

import copy
import csv
from pathlib import Path
import tempfile
import unittest
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "WaveHistory"))

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from Probe.test_verify_elliot_asof_probe import fixture
from verify_elliot_asof_probe import HEADERS
from track_elliot_wave_history import Tracker, describe_loss, has_successor, observations, track


def waves(tables):
    result = {}
    for point in tables["points"]:
        if point["frame"] == "16385":
            result.setdefault(point["wave_index"], []).append(point)
    return result


def write_rows(path, fields, rows):
    with path.open("w", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)


def collection(folder, variant="normal"):
    folder = Path(folder)
    index = folder / "series-index.csv"
    rows = []
    anchors = (36000, 39600, 43200) if variant == "reappeared" else (36000, 39600)
    for anchor in anchors:
        tables = fixture()
        run = tables["run"][0]
        run.update(requested_time=str(anchor), evaluated_time=str(anchor), tick_msc=str(anchor * 1000))
        for frame in tables["frames"]:
            frame.update(current_time=str(anchor), previous_time=str(anchor - 3600))
        if anchor == 39600:
            if variant == "failed":
                run["status"] = "ANALYSIS_FAILED"
            elif variant == "mixed":
                run["symbol"] = "EURUSD"
            elif variant == "gap":
                tables["frames"][-1]["previous_time"] = "32400"
            elif variant == "invalid_closed_bar":
                run["status"] = "TARGET_MISSED"
                tables["frames"][-1]["previous_time"] = "0"
            elif variant == "renumbered":
                for point in tables["points"]:
                    if point["frame"] == "16385" and point["elliot_index"] == "3":
                        point["elliot_index"] = "1"
                tables["legs"][1]["elliot_index"] = "1"
            elif variant in ("shifted_origins", "reappeared"):
                for point in tables["points"]:
                    point["time"] = str(int(point["time"]) + 3600)
                for leg in tables["legs"]:
                    for field in ("start_time", "end_time"):
                        leg[field] = str(int(leg[field]) + 3600)
        prefix = f"series-{anchor}-"
        for name, data in tables.items():
            if variant == "missing" and anchor == 39600 and name == "points":
                continue
            write_rows(folder / f"{prefix}{name}.csv", HEADERS[name], data)
        rows.append(dict(anchor_time=anchor, closed_bar_time=tables["frames"][-1]["previous_time"],
                         evaluated_time=anchor, status=run["status"], run_file=prefix + "run.csv"))
    write_rows(index, "anchor_time closed_bar_time evaluated_time status run_file".split(), rows)
    write_rows(folder / "series-collection.csv", "status start_time end_time last_anchor snapshots failures".split(),
               [dict(status="FINISHED", start_time=36000, end_time=anchors[-1] + 3600, last_anchor=anchors[-1],
                     snapshots=len(anchors), failures=int(variant in ("failed", "invalid_closed_bar")))])
    return index


class CompletionTests(unittest.TestCase):
    def test_internal_third_points_do_not_complete_parent(self):
        tables = fixture()
        group = waves(tables)
        leg = tables["legs"][1]
        self.assertTrue(has_successor(leg, group, 36000))
        group["0"] = group["0"][:6]
        self.assertFalse(has_successor(leg, group, 36000))

    def test_virtual_corrected_and_current_successors_do_not_complete(self):
        for field, value in (("is_added", "true"), ("is_correct", "true"), ("time", "36000"),
                             ("is_peak", "true"), ("price", "104")):
            tables = fixture()
            group = waves(tables)
            group["0"][2][field] = value
            with self.subTest(field=field):
                self.assertFalse(has_successor(tables["legs"][0], group, 36000))

    def test_corrected_leg_is_never_complete(self):
        tables = fixture()
        tables["legs"][0]["status"] = "CORRECTED_ENDPOINT"
        self.assertFalse(has_successor(tables["legs"][0], waves(tables), 36000))

    def test_fifth_wave_uses_matching_corrective_origin(self):
        tables = fixture()
        group = waves(tables)
        origin = dict(group["0"][-1], is_motive="false", is_uptrend="false", elliot_index="0")
        following = dict(origin, elliot_index="1", time="32400", price="104", is_peak="false")
        group["1"] = [origin, following]
        self.assertTrue(has_successor(tables["legs"][-1], group, 36000))
        origin["price"] = "106"
        self.assertFalse(has_successor(tables["legs"][-1], group, 36000))

    def test_shifting_wave_and_bar_indexes_preserves_identity(self):
        first, second = fixture(), fixture()
        for point in second["points"]:
            point["wave_index"] = "9"
            point["bar_index"] = str(int(point["bar_index"]) + 1)
        for leg in second["legs"]:
            leg["wave_index"] = "9"
        self.assertEqual(observations(first, 36000), observations(second, 39600))


class LossReasonTests(unittest.TestCase):
    def test_output_bounds_ignore_other_frames_and_include_boundaries(self):
        tables = fixture()
        previous = dict(tables["legs"][1])
        for point in tables["points"]:
            if point["frame"] != "16385":
                point["time"] = "1"
        for stamp, reason in (("3599", "BEFORE_OUTPUT_RANGE"), ("28801", "AFTER_OUTPUT_RANGE"),
                              ("3600", "ORIGIN_ABSENT_INSIDE_OUTPUT_RANGE"),
                              ("28800", "ORIGIN_ABSENT_INSIDE_OUTPUT_RANGE")):
            with self.subTest(stamp=stamp):
                details = describe_loss(dict(previous, start_time=stamp), tables)
                self.assertEqual(details["reason"], reason)
                self.assertEqual(details["output_range"], dict(first_point_time=3600, last_point_time=28800))

    def test_missing_origin_is_distinct_from_missing_leg(self):
        tables = fixture()
        previous = tables["legs"].pop(1)
        self.assertEqual(describe_loss(previous, tables)["reason"], "ORIGIN_REMAINS_WITHOUT_SAME_LEG")
        tables["points"] = [point for point in tables["points"]
                            if point["frame"] != "16385" or point["time"] != previous["start_time"]]
        self.assertEqual(describe_loss(previous, tables)["reason"], "ORIGIN_ABSENT_INSIDE_OUTPUT_RANGE")

    def test_relabel_candidate_requires_direction_and_both_endpoints(self):
        for change in ({}, {"is_uptrend": "false"}, {"end_time": "21601"},
                       {"start_price": "101.01"}, {"end_price": "104.01"}):
            tables = fixture()
            previous = dict(tables["legs"][1])
            tables["legs"][1].update(elliot_index="1", start_price="101.000", end_price="104.000")
            tables["legs"][1].update(change)
            details = describe_loss(previous, tables)
            with self.subTest(change=change):
                if not change:
                    self.assertEqual(details["reason"], "WAVE_NUMBER_CHANGED_CANDIDATE")
                    self.assertEqual(details["matching_wave_numbers"], [1])
                else:
                    self.assertEqual(details["reason"], "ORIGIN_REMAINS_WITHOUT_SAME_LEG")

    def test_missing_context_does_not_invent_a_reason(self):
        previous = fixture()["legs"][0]
        for tables in (None, dict(points=[], legs=[])):
            details = describe_loss(previous, tables)
            self.assertEqual(details, dict(reason="UNKNOWN", previous_values=previous))

    def test_lost_is_recorded_once_and_keeps_previous_values(self):
        tables = fixture()
        tracker = Tracker()
        items = observations(tables, 36000)
        tracker.accept(36000, items, tables)
        identity = next(key for key in items if key.startswith("H1:UP:3:"))
        previous = dict(tracker.states[identity]["values"])
        del items[identity]
        tables["legs"].pop(1)
        tracker.accept(39600, items, tables)
        tracker.accept(43200, items, tables)
        lost = [event for event in tracker.events if event["event"] == "LOST"]
        self.assertEqual(len(lost), 1)
        self.assertEqual(lost[0]["reason"], "ORIGIN_REMAINS_WITHOUT_SAME_LEG")
        self.assertEqual(lost[0]["previous_values"], previous)
        self.assertFalse(tracker.states[identity]["active"])

    def test_collection_records_loss_details_and_reason_totals(self):
        with tempfile.TemporaryDirectory() as folder:
            report = track(collection(folder, "shifted_origins"))
        self.assertEqual(report["status"], "OK")
        self.assertEqual(report["event_counts"]["LOST"], 3)
        self.assertEqual(report["lost_reason_counts"],
                         {"BEFORE_OUTPUT_RANGE": 1, "ORIGIN_ABSENT_INSIDE_OUTPUT_RANGE": 2})
        self.assertTrue(all("previous_values" in event and "output_range" in event
                            for event in report["events"] if event["event"] == "LOST"))


class ReappearanceTests(unittest.TestCase):
    def test_same_interval_records_last_seen_and_does_not_repeat(self):
        tracker = Tracker()
        item = observations(fixture(), 36000)["H1:UP:1:3600"][0]
        tracker.accept(36000, {"key": [item]})
        tracker.accept(39600, {"key": [item]})
        tracker.accept(43200, {})
        tracker.accept(46800, {"key": [item]})
        tracker.accept(50400, {"key": [item]})
        returning = [event for event in tracker.events if event["event"] == "REAPPEARED"]
        self.assertEqual(len(returning), 1)
        self.assertEqual(returning[0]["reappearance_type"], "SAME_GEOMETRY")
        self.assertEqual(returning[0]["previous_seen_at"], 39600)
        self.assertEqual(returning[0]["changed_fields"], {})
        self.assertEqual(returning[0]["before"], returning[0]["after"])

    def test_endpoint_updates_record_before_and_after(self):
        for changes in (dict(end_time="10800"), dict(end_price="103", pips="300"),
                        dict(start_price="99", pips="300")):
            tracker = Tracker()
            item = observations(fixture(), 36000)["H1:UP:1:3600"][0]
            tracker.accept(36000, {"key": [item]})
            tracker.accept(39600, {})
            tracker.accept(43200, {"key": [dict(item, **changes)]})
            event = next(event for event in tracker.events if event["event"] == "REAPPEARED")
            with self.subTest(changes=changes):
                self.assertEqual(event["reappearance_type"], "GEOMETRY_CHANGED")
                self.assertEqual(event["changed_fields"],
                                 {field: dict(before=item[field], after=value) for field, value in changes.items()})
                self.assertEqual(event["version"], 2)

    def test_flags_and_completion_changes_keep_same_geometry(self):
        tracker = Tracker()
        item = observations(fixture(), 36000)["H1:UP:1:3600"][0]
        before = dict(item, complete=False, status="CORRECTED_ENDPOINT", end_correct="true")
        tracker.accept(36000, {"key": [before]})
        tracker.gap(39600, "ANALYSIS_FAILED")
        tracker.accept(43200, {"key": [item]})
        event = next(event for event in tracker.events if event["event"] == "REAPPEARED")
        self.assertEqual(event["reappearance_type"], "SAME_GEOMETRY")
        self.assertEqual(set(event["changed_fields"]), {"complete", "status", "end_correct"})
        self.assertEqual(tracker.events[-1]["event"], "COMPLETE_AFTER_GAP")
        self.assertFalse(tracker.states["key"]["completion_transition_known"])

    def test_equivalent_number_formatting_does_not_change_geometry(self):
        tracker = Tracker()
        item = observations(fixture(), 36000)["H1:UP:1:3600"][0]
        tracker.accept(36000, {"key": [item]})
        tracker.accept(39600, {})
        tracker.accept(43200, {"key": [dict(item, start_price="100.000", end_price="102.000")]})
        event = next(event for event in tracker.events if event["event"] == "REAPPEARED")
        self.assertEqual(event["reappearance_type"], "SAME_GEOMETRY")
        self.assertEqual(set(event["changed_fields"]), {"start_price", "end_price"})

    def test_partial_geometry_is_unknown(self):
        tracker = Tracker()
        tracker.accept(1, {"key": [dict(pips="10", complete=False)]})
        tracker.accept(2, {})
        tracker.accept(3, {"key": [dict(pips="12", complete=False)]})
        event = next(event for event in tracker.events if event["event"] == "REAPPEARED")
        self.assertEqual(event["reappearance_type"], "UNKNOWN")
        self.assertEqual(event["changed_fields"], dict(pips=dict(before="10", after="12")))

    def test_collection_records_reappearance_totals(self):
        with tempfile.TemporaryDirectory() as folder:
            report = track(collection(folder, "reappeared"))
        self.assertEqual(report["status"], "OK")
        self.assertEqual(report["event_counts"]["REAPPEARED"], 3)
        self.assertEqual(report["reappearance_type_counts"], {"SAME_GEOMETRY": 3})
        self.assertTrue(all(event["previous_seen_at"] == 36000 for event in report["events"]
                            if event["event"] == "REAPPEARED"))


class WaveNumberLinkTests(unittest.TestCase):
    @staticmethod
    def item():
        return observations(fixture(), 36000)["H1:UP:3:10800"][0]

    def test_roundtrip_links_keys_without_merging_states(self):
        tracker = Tracker()
        third = self.item()
        first = dict(third, elliot_index="1")
        tracker.accept(36000, {"third": [third]})
        tracker.accept(39600, {"first": [first]})
        tracker.accept(43200, {"third": [third]})
        tracker.accept(46800, {"third": [third]})
        self.assertEqual([(link["from_key"], link["to_key"], link["from_wave_number"], link["to_wave_number"])
                          for link in tracker.wave_number_links], [("third", "first", 3, 1), ("first", "third", 1, 3)])
        first_link = tracker.wave_number_links[0]
        self.assertEqual(first_link["previous_seen_at"], 36000)
        self.assertEqual(first_link["before"], third)
        self.assertEqual(first_link["after"], first)
        self.assertEqual(tracker.states["third"]["first_seen"], 36000)
        self.assertEqual(tracker.states["first"]["first_seen"], 39600)
        self.assertFalse(tracker.states["first"]["active"])
        self.assertEqual([event["related_keys"] for event in tracker.events if event["event"] == "LOST"],
                         [["first"], ["third"]])

    def test_mismatched_direction_endpoints_or_same_number_are_not_linked(self):
        for changes in (dict(is_uptrend="false"), dict(start_time="10801"), dict(end_time="21601"),
                        dict(start_price="101.01"), dict(end_price="104.01"), dict(elliot_index="3")):
            tracker = Tracker()
            third = self.item()
            tracker.accept(36000, {"third": [third]})
            target = dict(third, elliot_index="1")
            target.update(changes)
            tracker.accept(39600, {"target": [target]})
            with self.subTest(changes=changes):
                self.assertEqual(tracker.wave_number_links, [])

    def test_gaps_or_prior_ambiguity_do_not_create_transitions(self):
        for mode in ("gap", "ambiguous"):
            tracker = Tracker()
            third = self.item()
            tracker.accept(36000, {"third": [third]})
            if mode == "gap":
                tracker.gap(39600, "ANALYSIS_FAILED")
            else:
                tracker.accept(39600, {"third": [third, copy.deepcopy(third)]})
            tracker.accept(43200, {"first": [dict(third, elliot_index="1")]})
            with self.subTest(mode=mode):
                self.assertEqual(tracker.wave_number_links, [])

    def test_all_candidates_and_ambiguous_targets_remain_visible(self):
        tracker = Tracker()
        third = self.item()
        first = dict(third, elliot_index="1")
        fifth = dict(third, elliot_index="5")
        tracker.accept(36000, {"third": [third]})
        tracker.accept(39600, {"first": [first, copy.deepcopy(first)], "fifth": [fifth]})
        self.assertEqual(len(tracker.wave_number_links), 3)
        self.assertTrue(all(link["source_candidate_count"] == 3 for link in tracker.wave_number_links))
        self.assertEqual([link["target_observation_count"] for link in tracker.wave_number_links], [1, 2, 2])
        lost = next(event for event in tracker.events if event["event"] == "LOST")
        self.assertEqual(lost["related_keys"], ["fifth", "first"])
        self.assertNotIn("first", tracker.states)

    def test_coexisting_numbers_are_not_a_disappearance_transition(self):
        tracker = Tracker()
        third = self.item()
        tracker.accept(36000, {"third": [third]})
        tracker.accept(39600, {"third": [third], "first": [dict(third, elliot_index="1")]})
        self.assertEqual(tracker.wave_number_links, [])

    def test_collection_exports_link_and_loss_reference(self):
        with tempfile.TemporaryDirectory() as folder:
            report = track(collection(folder, "renumbered"))
        self.assertEqual(report["status"], "OK")
        self.assertEqual(report["wave_number_link_count"], 1)
        link = report["wave_number_links"][0]
        self.assertEqual((link["from_key"], link["to_key"]), ("H1:UP:3:10800", "H1:UP:1:10800"))
        lost = next(event for event in report["events"] if event["event"] == "LOST")
        self.assertEqual(lost["reason"], "WAVE_NUMBER_CHANGED_CANDIDATE")
        self.assertEqual(lost["related_keys"], [link["to_key"]])


class TrackerTests(unittest.TestCase):
    def test_extension_then_completion_emits_once(self):
        tracker = Tracker()
        tracker.accept(1, {"key": [dict(pips="10", complete=False)]})
        tracker.accept(2, {"key": [dict(pips="12", complete=False)]})
        tracker.accept(3, {"key": [dict(pips="12", complete=True)]})
        tracker.accept(4, {"key": [dict(pips="12", complete=True)]})
        self.assertEqual([event["event"] for event in tracker.events], ["DISCOVERED", "UPDATED", "COMPLETED"])
        self.assertEqual(tracker.states["key"]["completion_observed_at"], 3)
        self.assertTrue(tracker.states["key"]["completion_transition_known"])

    def test_complete_revision_and_reopening_are_explicit(self):
        tracker = Tracker()
        tracker.accept(1, {"key": [dict(pips="10", complete=True)]})
        tracker.accept(2, {"key": [dict(pips="12", complete=True)]})
        tracker.accept(3, {"key": [dict(pips="12", complete=False)]})
        self.assertEqual([event["event"] for event in tracker.events],
                         ["DISCOVERED", "BASELINE_COMPLETE", "UPDATED", "REOPENED", "REVISED_COMPLETE", "REOPENED"])
        self.assertEqual(tracker.states["key"]["completion_observed_at"], 0)

    def test_lost_failed_and_ambiguous_break_continuity(self):
        for mode in ("lost", "failed", "ambiguous"):
            tracker = Tracker()
            item = dict(pips="10", complete=False)
            tracker.accept(1, {"key": [item]})
            if mode == "lost":
                tracker.accept(2, {})
            elif mode == "failed":
                tracker.gap(2, "ANALYSIS_FAILED")
            else:
                tracker.accept(2, {"key": [item, copy.deepcopy(item)]})
            tracker.accept(3, {"key": [dict(item, complete=True)]})
            with self.subTest(mode=mode):
                self.assertEqual(tracker.events[-1]["event"], "COMPLETE_AFTER_GAP")
                self.assertFalse(tracker.states["key"]["completion_transition_known"])

    def test_collection_roundtrip_deduplicates_historical_completions(self):
        with tempfile.TemporaryDirectory() as folder:
            report = track(collection(folder))
        self.assertEqual(report["status"], "OK")
        self.assertEqual(report["successful"], 2)
        self.assertEqual(report["event_counts"], {"DISCOVERED": 3, "BASELINE_COMPLETE": 2})

    def test_missing_failed_and_skipped_snapshots_report_partial(self):
        for variant in ("missing", "failed", "gap", "invalid_closed_bar"):
            with tempfile.TemporaryDirectory() as folder:
                report = track(collection(folder, variant))
            with self.subTest(variant=variant):
                self.assertEqual(report["status"], "PARTIAL")
                self.assertEqual(report["event_counts"]["GAP"], 1)
                self.assertNotIn("COMPLETED", report["event_counts"])
                self.assertNotIn("LOST", report["event_counts"])
                self.assertEqual(report["lost_reason_counts"], {})

    def test_mixed_symbol_collection_is_rejected(self):
        with tempfile.TemporaryDirectory() as folder:
            with self.assertRaisesRegex(RuntimeError, "mixes symbols"):
                track(collection(folder, "mixed"))


if __name__ == "__main__":
    unittest.main()
