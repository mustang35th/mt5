"""Resolve equivalent H1 parent candidates without changing raw Wave evidence.

Wave confirmation is provenance, not leg completion. Exact interval semantics
and completion witnesses must agree; unresolved alternatives remain ambiguous.
The immutable V1 tracker still handles transitions, gaps and renumbering.
"""

from collections import defaultdict
from decimal import Decimal

from import_elliot_wave_history import canonical, digest
from persist_elliot_wave_history import completion_evidence, leg_key, point_groups
from track_elliot_wave_history import observations
from verify_elliot_asof_probe import require, truth


IDENTITY_POLICY = "EQUIVALENT_PARENT_CANDIDATES_V2"
DECIMALS = {"price", "pips", "start_price", "end_price", "pip_size", "endpoint_segment_pips"}
INTEGERS = {"frame", "elliot_index", "time", "start_time", "end_time", "bars", "elapsed_seconds", "constituent_points"}
BOOLEANS = {"is_peak", "is_added", "is_correct", "is_motive", "is_uptrend", "start_added", "end_added", "start_correct", "end_correct", "real_successor_in_wave"}
POINT_FIELDS = ("frame", "elliot_index", "label", "sub_label", "time", "price",
                "is_peak", "is_added", "is_correct", "is_motive", "is_uptrend")
LEG_IGNORED = {"wave_index", "wave_confirmed", "start_point_index", "end_point_index"}


def normalized_value(field, value):
    """Compare exact decimals, retaining MQL's 12 places without rounding precision."""
    if field in DECIMALS:
        parsed = Decimal(value)
        require(parsed.is_finite(), "non-finite candidate number")
        if parsed == 0:
            parsed = Decimal(0)
        text = format(parsed, "f")
        whole, separator, fraction = text.partition(".")
        return whole + "." + fraction.rstrip("0").ljust(12, "0")
    if field in INTEGERS:
        return str(int(value))
    if field in BOOLEANS:
        return str(truth(value)).lower()
    return value


def point_signature(point, include_pips=False):
    """Ignore source positions and incoming width at the interval's origin only."""
    fields = list(POINT_FIELDS)
    if include_pips:
        fields.append("pips")
    return {field: normalized_value(field, point[field]) for field in fields}


def witness_signature(tables, evidence):
    """Compare semantic witnesses while preserving original row references separately."""
    if evidence is None:
        return None
    points = tables["points"]
    result = dict(policy=evidence["policy"], route=evidence["route"],
                  successor=point_signature(points[evidence["successor_row"]]))
    origin = evidence["corrective_origin_row"]
    result["corrective_origin"] = None
    if origin is not None:
        result["corrective_origin"] = point_signature(points[origin])
    return result


def resolve_candidates(tables, anchor):
    """Return logical candidates and a lossless mapping to all original candidates.

    Group order follows first source occurrence only for stable database references.
    Neither source position nor confirmation is a priority for semantic selection.
    """
    extracted = observations(tables, anchor)
    groups = point_groups(tables)
    source_counts = defaultdict(int)
    grouped = defaultdict(dict)
    for position, leg in enumerate(tables["legs"]):
        key = leg_key(leg)
        candidate = extracted[key][source_counts[key]]
        source_counts[key] += 1
        candidate = {field: normalized_value(field, value) for field, value in candidate.items()}
        start, end = int(leg["start_point_index"]), int(leg["end_point_index"])
        interval = groups[leg["wave_index"]][start:end + 1]
        require(len(interval) == end - start + 1 and end > start, "invalid candidate interval")
        evidence = completion_evidence(leg, groups, anchor)
        require((evidence is not None) == candidate["complete"], "candidate witness disagrees")
        signature = dict(
            leg={field: normalized_value(field, value) for field, value in leg.items() if field not in LEG_IGNORED},
            points=[point_signature(point, index > 0) for index, (_, point) in enumerate(interval)],
            complete=candidate["complete"], witness=witness_signature(tables, evidence))
        signature_text = canonical(signature)
        if signature_text not in grouped[key]:
            grouped[key][signature_text] = dict(candidate=candidate, representative_row=position, members=[])
        group = grouped[key][signature_text]
        # A numeric spelling difference must not change the chosen tracking values.
        require(group["candidate"] == candidate, "equivalent signature has different tracking values")
        group["members"].append(dict(source_leg_row_no=position, source_wave_index=int(leg["wave_index"]),
            wave_confirmed=truth(leg["wave_confirmed"]), point_rows=[row for row, _ in interval],
            completion_evidence=evidence, signature_hash=digest(signature_text.encode("utf-8"))))
    items, resolutions = {}, {}
    for key, signatures in grouped.items():
        logical = list(signatures.values())
        items[key] = [group["candidate"] for group in logical]
        flags = {member["wave_confirmed"] for group in logical for member in group["members"]}
        state = "MIXED"
        if flags == {True}:
            state = "CONFIRMED"
        elif flags == {False}:
            state = "UNCONFIRMED"
        kind = "CONFLICT"
        if len(logical) == 1:
            kind = "SINGLE"
            if source_counts[key] > 1:
                kind = "COALESCED"
        resolutions[key] = dict(raw_candidate_count=source_counts[key], logical_candidate_count=len(logical),
                                resolution_kind=kind, confirmed_state=state, groups=logical)
    return items, resolutions
