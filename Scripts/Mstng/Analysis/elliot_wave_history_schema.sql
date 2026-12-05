-- Research-only Elliot wave history schema, version 1.
-- Raw observations, versioned tracking and aggregation are separate layers.
-- Application enables foreign_keys before executing this transaction.
BEGIN IMMEDIATE;
CREATE TABLE wave_collections (
    id INTEGER PRIMARY KEY,
    source_hash TEXT NOT NULL UNIQUE,
    source_format_version INTEGER NOT NULL CHECK (source_format_version = 1),
    manifest_json TEXT NOT NULL,
    cohort_json TEXT,
    symbol_name TEXT,
    environment TEXT NOT NULL DEFAULT 'UNKNOWN',
    server_name TEXT,
    provenance_json TEXT NOT NULL,
    period_start INTEGER,
    period_end_exclusive INTEGER,
    expected_observations INTEGER,
    source_collection_json TEXT NOT NULL,
    import_status TEXT NOT NULL CHECK (import_status IN ('IMPORTING','READY','PARTIAL','FAILED')),
    import_error TEXT,
    CHECK (period_end_exclusive > period_start),
    CHECK (expected_observations >= 0)
);
CREATE TABLE wave_observations (
    id INTEGER PRIMARY KEY,
    collection_id INTEGER NOT NULL REFERENCES wave_collections(id) ON DELETE RESTRICT,
    sequence_no INTEGER NOT NULL CHECK (sequence_no > 0),
    anchor_time INTEGER NOT NULL,
    evaluated_time INTEGER,
    closed_bar_time INTEGER,
    source_status TEXT NOT NULL,
    validation_status TEXT NOT NULL CHECK (validation_status IN ('OK','ERROR')),
    error_code TEXT,
    error_detail TEXT,
    payload_version INTEGER NOT NULL CHECK (payload_version = 1),
    payload_hash TEXT NOT NULL,
    payload_json TEXT NOT NULL,
    UNIQUE (collection_id, sequence_no),
    UNIQUE (collection_id, anchor_time),
    UNIQUE (id, collection_id),
    CHECK ((validation_status = 'OK' AND error_code IS NULL AND error_detail IS NULL)
        OR (validation_status = 'ERROR' AND error_code IS NOT NULL AND error_detail IS NOT NULL))
);
CREATE TABLE wave_tracking_runs (
    id INTEGER PRIMARY KEY,
    collection_id INTEGER NOT NULL REFERENCES wave_collections(id) ON DELETE RESTRICT,
    tracker_version TEXT NOT NULL,
    tracker_source_hash TEXT NOT NULL,
    tracking_config_hash TEXT NOT NULL,
    completion_policy_version TEXT NOT NULL,
    status TEXT NOT NULL CHECK (status IN ('BUILDING','READY','PARTIAL','FAILED')),
    last_committed_sequence_no INTEGER NOT NULL DEFAULT 0 CHECK (last_committed_sequence_no >= 0),
    error_detail TEXT,
    UNIQUE (collection_id, tracker_version, tracker_source_hash, tracking_config_hash, completion_policy_version),
    UNIQUE (id, collection_id)
);
CREATE TABLE wave_legs (
    id INTEGER PRIMARY KEY,
    tracking_run_id INTEGER NOT NULL REFERENCES wave_tracking_runs(id) ON DELETE RESTRICT,
    timeframe INTEGER NOT NULL CHECK (timeframe > 0),
    direction TEXT NOT NULL CHECK (direction IN ('UP','DOWN')),
    wave_number INTEGER NOT NULL CHECK (wave_number IN (1,3,5)),
    start_time INTEGER NOT NULL CHECK (start_time > 0),
    legacy_key TEXT NOT NULL,
    UNIQUE (tracking_run_id, timeframe, direction, wave_number, start_time),
    UNIQUE (id, tracking_run_id)
);
CREATE TABLE wave_leg_observations (
    id INTEGER PRIMARY KEY,
    collection_id INTEGER NOT NULL,
    tracking_run_id INTEGER NOT NULL,
    leg_id INTEGER NOT NULL,
    observation_id INTEGER NOT NULL,
    candidate_no INTEGER NOT NULL CHECK (candidate_no > 0),
    candidate_count INTEGER NOT NULL CHECK (candidate_count >= candidate_no),
    identity_status TEXT NOT NULL CHECK (identity_status IN ('UNIQUE','AMBIGUOUS')),
    tracker_version_no INTEGER,
    source_wave_index INTEGER NOT NULL CHECK (source_wave_index >= 0),
    source_leg_row_no INTEGER NOT NULL CHECK (source_leg_row_no >= 0),
    start_point_index INTEGER NOT NULL CHECK (start_point_index >= 0),
    end_point_index INTEGER NOT NULL CHECK (end_point_index >= 0),
    start_time INTEGER NOT NULL,
    end_time INTEGER NOT NULL,
    start_price REAL NOT NULL,
    end_price REAL NOT NULL,
    pip_size REAL NOT NULL CHECK (pip_size > 0),
    pips REAL NOT NULL,
    elapsed_seconds INTEGER NOT NULL,
    leg_status TEXT NOT NULL CHECK (leg_status IN ('OBSERVED','VIRTUAL_ENDPOINT','CORRECTED_ENDPOINT','INCOMPLETE_ENDPOINT','INVALID_SEGMENT')),
    start_added INTEGER NOT NULL CHECK (start_added IN (0,1)),
    end_added INTEGER NOT NULL CHECK (end_added IN (0,1)),
    start_correct INTEGER NOT NULL CHECK (start_correct IN (0,1)),
    end_correct INTEGER NOT NULL CHECK (end_correct IN (0,1)),
    constituent_points INTEGER NOT NULL CHECK (constituent_points > 0),
    is_complete INTEGER NOT NULL CHECK (is_complete IN (0,1)),
    completion_evidence_json TEXT,
    FOREIGN KEY (tracking_run_id, collection_id) REFERENCES wave_tracking_runs(id, collection_id) ON DELETE RESTRICT,
    FOREIGN KEY (observation_id, collection_id) REFERENCES wave_observations(id, collection_id) ON DELETE RESTRICT,
    FOREIGN KEY (leg_id, tracking_run_id) REFERENCES wave_legs(id, tracking_run_id) ON DELETE RESTRICT,
    UNIQUE (tracking_run_id, observation_id, leg_id, candidate_no),
    UNIQUE (id, tracking_run_id),
    UNIQUE (id, tracking_run_id, leg_id),
    UNIQUE (id, tracking_run_id, leg_id, observation_id),
    CHECK ((identity_status = 'UNIQUE' AND candidate_count = 1 AND tracker_version_no IS NOT NULL AND tracker_version_no > 0)
        OR (identity_status = 'AMBIGUOUS' AND candidate_count > 1 AND tracker_version_no IS NULL)),
    CHECK (is_complete = 0 OR completion_evidence_json IS NOT NULL)
);
CREATE TABLE wave_events (
    id INTEGER PRIMARY KEY,
    collection_id INTEGER NOT NULL,
    tracking_run_id INTEGER NOT NULL,
    event_sequence_no INTEGER NOT NULL CHECK (event_sequence_no > 0),
    observation_id INTEGER NOT NULL,
    leg_id INTEGER,
    event_type TEXT NOT NULL CHECK (event_type IN ('DISCOVERED','UPDATED','BASELINE_COMPLETE','COMPLETED','COMPLETE_AFTER_GAP','REVISED_COMPLETE','REOPENED','LOST','REAPPEARED','GAP','AMBIGUOUS')),
    tracker_version_no INTEGER,
    before_leg_observation_id INTEGER,
    after_leg_observation_id INTEGER,
    reason_code TEXT,
    reappearance_type TEXT CHECK (reappearance_type IN ('SAME_GEOMETRY','GEOMETRY_CHANGED','UNKNOWN')),
    previous_seen_at INTEGER,
    detail_version INTEGER NOT NULL CHECK (detail_version > 0),
    detail_json TEXT NOT NULL,
    FOREIGN KEY (tracking_run_id, collection_id) REFERENCES wave_tracking_runs(id, collection_id) ON DELETE RESTRICT,
    FOREIGN KEY (observation_id, collection_id) REFERENCES wave_observations(id, collection_id) ON DELETE RESTRICT,
    FOREIGN KEY (leg_id, tracking_run_id) REFERENCES wave_legs(id, tracking_run_id) ON DELETE RESTRICT,
    FOREIGN KEY (before_leg_observation_id, tracking_run_id, leg_id) REFERENCES wave_leg_observations(id, tracking_run_id, leg_id) ON DELETE RESTRICT,
    FOREIGN KEY (after_leg_observation_id, tracking_run_id, leg_id, observation_id) REFERENCES wave_leg_observations(id, tracking_run_id, leg_id, observation_id) ON DELETE RESTRICT,
    UNIQUE (tracking_run_id, event_sequence_no),
    UNIQUE (id, tracking_run_id),
    UNIQUE (id, tracking_run_id, leg_id),
    CHECK ((event_type = 'GAP' AND leg_id IS NULL AND before_leg_observation_id IS NULL AND after_leg_observation_id IS NULL)
        OR (event_type != 'GAP' AND leg_id IS NOT NULL))
);
CREATE TABLE wave_number_links (
    id INTEGER PRIMARY KEY,
    tracking_run_id INTEGER NOT NULL REFERENCES wave_tracking_runs(id) ON DELETE RESTRICT,
    lost_event_id INTEGER NOT NULL,
    from_leg_observation_id INTEGER NOT NULL,
    to_leg_observation_id INTEGER NOT NULL,
    match_policy_version TEXT NOT NULL,
    source_candidate_count INTEGER NOT NULL CHECK (source_candidate_count > 0),
    target_observation_count INTEGER NOT NULL CHECK (target_observation_count > 0),
    FOREIGN KEY (lost_event_id, tracking_run_id) REFERENCES wave_events(id, tracking_run_id) ON DELETE RESTRICT,
    FOREIGN KEY (from_leg_observation_id, tracking_run_id) REFERENCES wave_leg_observations(id, tracking_run_id) ON DELETE RESTRICT,
    FOREIGN KEY (to_leg_observation_id, tracking_run_id) REFERENCES wave_leg_observations(id, tracking_run_id) ON DELETE RESTRICT,
    UNIQUE (lost_event_id, from_leg_observation_id, to_leg_observation_id),
    CHECK (from_leg_observation_id != to_leg_observation_id)
);
CREATE TABLE wave_aggregation_runs (
    id INTEGER PRIMARY KEY,
    collection_id INTEGER NOT NULL,
    tracking_run_id INTEGER NOT NULL,
    policy_version TEXT NOT NULL,
    aggregator_source_hash TEXT NOT NULL,
    parameters_hash TEXT NOT NULL,
    parameters_json TEXT NOT NULL,
    period_start INTEGER NOT NULL,
    period_end_exclusive INTEGER NOT NULL CHECK (period_end_exclusive > period_start),
    cutoff_observation_id INTEGER NOT NULL,
    cutoff_event_sequence_no INTEGER NOT NULL CHECK (cutoff_event_sequence_no >= 0),
    status TEXT NOT NULL CHECK (status IN ('BUILDING','READY','FAILED')),
    summary_json TEXT,
    FOREIGN KEY (tracking_run_id, collection_id) REFERENCES wave_tracking_runs(id, collection_id) ON DELETE RESTRICT,
    FOREIGN KEY (cutoff_observation_id, collection_id) REFERENCES wave_observations(id, collection_id) ON DELETE RESTRICT,
    UNIQUE (tracking_run_id, policy_version, aggregator_source_hash, parameters_hash, cutoff_observation_id, cutoff_event_sequence_no),
    UNIQUE (id, tracking_run_id),
    CHECK (status != 'READY' OR summary_json IS NOT NULL)
);
CREATE TABLE wave_aggregation_items (
    id INTEGER PRIMARY KEY,
    tracking_run_id INTEGER NOT NULL,
    aggregation_run_id INTEGER NOT NULL,
    leg_id INTEGER NOT NULL,
    disposition TEXT NOT NULL CHECK (disposition IN ('ADOPTED','BASELINE_COMPLETE','COMPLETE_AFTER_GAP','END_OUTSIDE_PERIOD','COMPLETION_OUTSIDE_PERIOD','WAVE_NUMBER_LINK_CANDIDATE','NEVER_COMPLETE')),
    first_completion_event_id INTEGER,
    first_completion_kind TEXT CHECK (first_completion_kind IN ('COMPLETED','BASELINE_COMPLETE','COMPLETE_AFTER_GAP','REVISED_COMPLETE')),
    first_leg_observation_id INTEGER,
    last_leg_observation_id INTEGER,
    last_presence_status TEXT NOT NULL CHECK (last_presence_status IN ('PRESENT','ABSENT','UNKNOWN')),
    last_seen_complete INTEGER CHECK (last_seen_complete IN (0,1)),
    reopened_count INTEGER NOT NULL CHECK (reopened_count >= 0),
    latest_geometry_changed INTEGER CHECK (latest_geometry_changed IN (0,1)),
    exclusion_detail_json TEXT NOT NULL,
    FOREIGN KEY (aggregation_run_id, tracking_run_id) REFERENCES wave_aggregation_runs(id, tracking_run_id) ON DELETE RESTRICT,
    FOREIGN KEY (leg_id, tracking_run_id) REFERENCES wave_legs(id, tracking_run_id) ON DELETE RESTRICT,
    FOREIGN KEY (first_completion_event_id, tracking_run_id, leg_id) REFERENCES wave_events(id, tracking_run_id, leg_id) ON DELETE RESTRICT,
    FOREIGN KEY (first_leg_observation_id, tracking_run_id, leg_id) REFERENCES wave_leg_observations(id, tracking_run_id, leg_id) ON DELETE RESTRICT,
    FOREIGN KEY (last_leg_observation_id, tracking_run_id, leg_id) REFERENCES wave_leg_observations(id, tracking_run_id, leg_id) ON DELETE RESTRICT,
    UNIQUE (aggregation_run_id, leg_id),
    CHECK (disposition != 'ADOPTED' OR (first_completion_event_id IS NOT NULL AND first_leg_observation_id IS NOT NULL AND first_completion_kind = 'COMPLETED'))
);
CREATE INDEX wave_leg_observations_leg ON wave_leg_observations(leg_id, observation_id);
CREATE INDEX wave_events_observation ON wave_events(tracking_run_id, observation_id, event_sequence_no);
CREATE INDEX wave_events_leg ON wave_events(leg_id, event_sequence_no);
CREATE INDEX wave_number_links_from ON wave_number_links(from_leg_observation_id);
CREATE INDEX wave_number_links_to ON wave_number_links(to_leg_observation_id);
CREATE INDEX wave_aggregation_items_disposition ON wave_aggregation_items(aggregation_run_id, disposition);
PRAGMA application_id = 1163351624;
PRAGMA user_version = 1;
COMMIT;
