-- Research-only internal Elliot subwave database, version 1 (ELSW).
-- Raw price payloads remain in the read-only parent history database.
-- Registration is implemented first; tracking and aggregation tables start empty.
BEGIN IMMEDIATE;
CREATE TABLE subwave_sources (
    id INTEGER PRIMARY KEY,
    source_binding_hash TEXT NOT NULL UNIQUE,
    source_hash TEXT NOT NULL,
    original_collection_id INTEGER NOT NULL CHECK (original_collection_id > 0),
    original_schema_version INTEGER NOT NULL CHECK (original_schema_version = 1),
    original_application_id INTEGER NOT NULL,
    cohort_json TEXT NOT NULL,
    metadata_json TEXT NOT NULL,
    period_start INTEGER NOT NULL,
    period_end_exclusive INTEGER NOT NULL CHECK (period_end_exclusive > period_start),
    expected_observations INTEGER NOT NULL CHECK (expected_observations > 0),
    data_quality TEXT NOT NULL CHECK (data_quality IN ('READY','PARTIAL')),
    registration_status TEXT NOT NULL CHECK (registration_status IN ('REGISTERING','READY')),
    original_path_hint TEXT NOT NULL
);
CREATE TABLE subwave_source_observations (
    id INTEGER PRIMARY KEY,
    source_id INTEGER NOT NULL REFERENCES subwave_sources(id) ON DELETE RESTRICT,
    original_observation_id INTEGER NOT NULL CHECK (original_observation_id > 0),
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
    UNIQUE (source_id, sequence_no),
    UNIQUE (source_id, anchor_time),
    UNIQUE (source_id, original_observation_id),
    UNIQUE (id, source_id),
    CHECK ((validation_status = 'OK' AND error_code IS NULL AND error_detail IS NULL)
        OR (validation_status = 'ERROR' AND error_code IS NOT NULL AND error_detail IS NOT NULL))
);
CREATE TABLE subwave_tracking_runs (
    id INTEGER PRIMARY KEY,
    source_id INTEGER NOT NULL REFERENCES subwave_sources(id) ON DELETE RESTRICT,
    policy_version TEXT NOT NULL,
    implementation_hash TEXT NOT NULL,
    implementation_json TEXT NOT NULL,
    config_hash TEXT NOT NULL,
    config_json TEXT NOT NULL,
    status TEXT NOT NULL CHECK (status IN ('BUILDING','READY','FAILED')),
    data_quality TEXT NOT NULL CHECK (data_quality IN ('READY','PARTIAL')),
    last_committed_sequence_no INTEGER NOT NULL DEFAULT 0 CHECK (last_committed_sequence_no >= 0),
    error_detail TEXT,
    UNIQUE (source_id, policy_version, implementation_hash, config_hash),
    UNIQUE (id, source_id)
);
CREATE TABLE subwave_keys (
    id INTEGER PRIMARY KEY,
    tracking_run_id INTEGER NOT NULL REFERENCES subwave_tracking_runs(id) ON DELETE RESTRICT,
    timeframe INTEGER NOT NULL CHECK (timeframe = 16385),
    direction TEXT NOT NULL CHECK (direction IN ('UP','DOWN')),
    parent_number INTEGER NOT NULL CHECK (parent_number IN (1,3,5)),
    parent_start_time INTEGER NOT NULL,
    sub_label TEXT NOT NULL CHECK (sub_label IN ('i','iii','v')),
    sub_start_time INTEGER NOT NULL,
    legacy_key TEXT NOT NULL,
    first_accepted_sequence_no INTEGER CHECK (first_accepted_sequence_no > 0),
    UNIQUE (tracking_run_id, legacy_key),
    UNIQUE (tracking_run_id, timeframe, direction, parent_number, parent_start_time, sub_label, sub_start_time),
    UNIQUE (id, tracking_run_id)
);
CREATE TABLE subwave_candidate_observations (
    id INTEGER PRIMARY KEY,
    source_id INTEGER NOT NULL,
    tracking_run_id INTEGER NOT NULL,
    observation_id INTEGER NOT NULL,
    key_id INTEGER NOT NULL,
    candidate_ordinal INTEGER NOT NULL CHECK (candidate_ordinal >= 0),
    key_candidate_ordinal INTEGER NOT NULL CHECK (key_candidate_ordinal >= 0),
    key_candidate_count INTEGER NOT NULL CHECK (key_candidate_count > key_candidate_ordinal),
    start_time INTEGER NOT NULL,
    end_time INTEGER NOT NULL,
    start_price TEXT NOT NULL,
    end_price TEXT NOT NULL,
    pip_size TEXT NOT NULL,
    pips TEXT NOT NULL,
    parent_sequence_json TEXT NOT NULL,
    candidate_status TEXT NOT NULL,
    is_complete INTEGER NOT NULL CHECK (is_complete IN (0,1)),
    completion_reason TEXT NOT NULL,
    successor_kind TEXT,
    start_point_row INTEGER NOT NULL CHECK (start_point_row >= 0),
    end_point_row INTEGER NOT NULL CHECK (end_point_row >= 0),
    successor_point_row INTEGER CHECK (successor_point_row >= 0),
    successor_origin_row INTEGER CHECK (successor_origin_row >= 0),
    candidate_json TEXT NOT NULL,
    candidate_hash TEXT NOT NULL,
    FOREIGN KEY (tracking_run_id, source_id) REFERENCES subwave_tracking_runs(id, source_id) ON DELETE RESTRICT,
    FOREIGN KEY (observation_id, source_id) REFERENCES subwave_source_observations(id, source_id) ON DELETE RESTRICT,
    FOREIGN KEY (key_id, tracking_run_id) REFERENCES subwave_keys(id, tracking_run_id) ON DELETE RESTRICT,
    UNIQUE (tracking_run_id, observation_id, candidate_ordinal),
    UNIQUE (tracking_run_id, observation_id, key_id, key_candidate_ordinal),
    UNIQUE (id, tracking_run_id, key_id),
    UNIQUE (id, tracking_run_id, key_id, observation_id),
    CHECK ((is_complete = 0 AND successor_kind IS NULL AND successor_point_row IS NULL)
        OR (is_complete = 1 AND candidate_status = 'OBSERVED' AND successor_kind IS NOT NULL AND successor_point_row IS NOT NULL))
);
CREATE TABLE subwave_events (
    id INTEGER PRIMARY KEY,
    source_id INTEGER NOT NULL,
    tracking_run_id INTEGER NOT NULL,
    observation_id INTEGER NOT NULL,
    key_id INTEGER NOT NULL,
    event_sequence_no INTEGER NOT NULL CHECK (event_sequence_no > 0),
    event_type TEXT NOT NULL CHECK (event_type IN ('UPDATED','LOST','REAPPEARED','REOPENED','AMBIGUOUS',
        'COMPLETION_EVIDENCE_CHANGED','FIRST_SEEN_COMPLETE','OBSERVED_TRANSITION','AFTER_GAP',
        'AFTER_DISAPPEARANCE','AFTER_INVALID_ENDPOINT','AFTER_AMBIGUOUS_EVIDENCE')),
    before_candidate_id INTEGER,
    after_candidate_id INTEGER,
    detail_json TEXT NOT NULL,
    FOREIGN KEY (tracking_run_id, source_id) REFERENCES subwave_tracking_runs(id, source_id) ON DELETE RESTRICT,
    FOREIGN KEY (observation_id, source_id) REFERENCES subwave_source_observations(id, source_id) ON DELETE RESTRICT,
    FOREIGN KEY (key_id, tracking_run_id) REFERENCES subwave_keys(id, tracking_run_id) ON DELETE RESTRICT,
    FOREIGN KEY (before_candidate_id, tracking_run_id, key_id) REFERENCES subwave_candidate_observations(id, tracking_run_id, key_id) ON DELETE RESTRICT,
    FOREIGN KEY (after_candidate_id, tracking_run_id, key_id, observation_id) REFERENCES subwave_candidate_observations(id, tracking_run_id, key_id, observation_id) ON DELETE RESTRICT,
    UNIQUE (tracking_run_id, event_sequence_no)
);
CREATE TABLE subwave_gaps (
    id INTEGER PRIMARY KEY,
    source_id INTEGER NOT NULL,
    tracking_run_id INTEGER NOT NULL,
    detected_observation_id INTEGER NOT NULL,
    gap_sequence_no INTEGER NOT NULL CHECK (gap_sequence_no > 0),
    lower_time INTEGER NOT NULL,
    upper_time INTEGER NOT NULL CHECK (upper_time >= lower_time),
    lower_inclusive INTEGER NOT NULL CHECK (lower_inclusive IN (0,1)),
    upper_inclusive INTEGER NOT NULL CHECK (upper_inclusive IN (0,1)),
    reason TEXT NOT NULL,
    FOREIGN KEY (tracking_run_id, source_id) REFERENCES subwave_tracking_runs(id, source_id) ON DELETE RESTRICT,
    FOREIGN KEY (detected_observation_id, source_id) REFERENCES subwave_source_observations(id, source_id) ON DELETE RESTRICT,
    UNIQUE (tracking_run_id, gap_sequence_no)
);
CREATE TABLE subwave_first_completions (
    id INTEGER PRIMARY KEY,
    source_id INTEGER NOT NULL,
    tracking_run_id INTEGER NOT NULL,
    key_id INTEGER NOT NULL,
    observation_id INTEGER NOT NULL,
    candidate_id INTEGER NOT NULL,
    completion_kind TEXT NOT NULL CHECK (completion_kind IN ('FIRST_SEEN_COMPLETE','OBSERVED_TRANSITION',
        'AFTER_GAP','AFTER_DISAPPEARANCE','AFTER_INVALID_ENDPOINT','AFTER_AMBIGUOUS_EVIDENCE')),
    first_values_json TEXT NOT NULL,
    FOREIGN KEY (tracking_run_id, source_id) REFERENCES subwave_tracking_runs(id, source_id) ON DELETE RESTRICT,
    FOREIGN KEY (observation_id, source_id) REFERENCES subwave_source_observations(id, source_id) ON DELETE RESTRICT,
    FOREIGN KEY (candidate_id, tracking_run_id, key_id, observation_id) REFERENCES subwave_candidate_observations(id, tracking_run_id, key_id, observation_id) ON DELETE RESTRICT,
    UNIQUE (tracking_run_id, key_id),
    UNIQUE (id, tracking_run_id),
    UNIQUE (id, tracking_run_id, key_id)
);
CREATE TABLE subwave_geometry_links (
    id INTEGER PRIMARY KEY,
    tracking_run_id INTEGER NOT NULL,
    key_id INTEGER NOT NULL,
    geometry_key TEXT NOT NULL,
    first_candidate_id INTEGER NOT NULL,
    FOREIGN KEY (first_candidate_id, tracking_run_id, key_id) REFERENCES subwave_candidate_observations(id, tracking_run_id, key_id) ON DELETE RESTRICT,
    UNIQUE (tracking_run_id, geometry_key, key_id)
);
CREATE TABLE subwave_aggregation_runs (
    id INTEGER PRIMARY KEY,
    source_id INTEGER NOT NULL,
    tracking_run_id INTEGER NOT NULL,
    policy_version TEXT NOT NULL,
    aggregator_hash TEXT NOT NULL,
    parameters_hash TEXT NOT NULL,
    parameters_json TEXT NOT NULL,
    period_start INTEGER NOT NULL,
    period_end_exclusive INTEGER NOT NULL CHECK (period_end_exclusive > period_start),
    processed_cutoff_observation_id INTEGER NOT NULL,
    classification_cutoff_observation_id INTEGER NOT NULL,
    status TEXT NOT NULL CHECK (status IN ('BUILDING','READY','FAILED')),
    summary_json TEXT,
    error_detail TEXT,
    FOREIGN KEY (tracking_run_id, source_id) REFERENCES subwave_tracking_runs(id, source_id) ON DELETE RESTRICT,
    FOREIGN KEY (processed_cutoff_observation_id, source_id) REFERENCES subwave_source_observations(id, source_id) ON DELETE RESTRICT,
    FOREIGN KEY (classification_cutoff_observation_id, source_id) REFERENCES subwave_source_observations(id, source_id) ON DELETE RESTRICT,
    UNIQUE (tracking_run_id, aggregator_hash, parameters_hash),
    UNIQUE (id, tracking_run_id),
    CHECK (status != 'READY' OR summary_json IS NOT NULL)
);
CREATE TABLE subwave_shape_items (
    id INTEGER PRIMARY KEY,
    tracking_run_id INTEGER NOT NULL,
    aggregation_run_id INTEGER NOT NULL,
    segment_id TEXT NOT NULL,
    geometry_key TEXT NOT NULL,
    first_completion_id INTEGER NOT NULL,
    label TEXT NOT NULL CHECK (label IN ('i','iii','v','CHANGED')),
    direction TEXT NOT NULL CHECK (direction IN ('UP','DOWN')),
    parent_number INTEGER NOT NULL CHECK (parent_number IN (0,1,3,5)),
    period_bucket TEXT NOT NULL CHECK (period_bucket IN ('IN_PERIOD','CARRYOVER','OUTSIDE_PERIOD')),
    disposition TEXT NOT NULL CHECK (disposition IN ('ADOPTED','EXCLUDED')),
    exclusion_reasons_json TEXT NOT NULL,
    detail_json TEXT NOT NULL,
    FOREIGN KEY (aggregation_run_id, tracking_run_id) REFERENCES subwave_aggregation_runs(id, tracking_run_id) ON DELETE RESTRICT,
    FOREIGN KEY (first_completion_id, tracking_run_id) REFERENCES subwave_first_completions(id, tracking_run_id) ON DELETE RESTRICT,
    UNIQUE (aggregation_run_id, segment_id),
    UNIQUE (aggregation_run_id, geometry_key),
    UNIQUE (id, tracking_run_id),
    CHECK (disposition != 'ADOPTED' OR period_bucket = 'IN_PERIOD')
);
CREATE TABLE subwave_shape_members (
    id INTEGER PRIMARY KEY,
    tracking_run_id INTEGER NOT NULL,
    shape_item_id INTEGER NOT NULL,
    key_id INTEGER NOT NULL,
    is_source INTEGER NOT NULL CHECK (is_source IN (0,1)),
    is_related INTEGER NOT NULL CHECK (is_related IN (0,1)),
    interpretation_candidate_id INTEGER NOT NULL,
    first_completion_id INTEGER,
    FOREIGN KEY (shape_item_id, tracking_run_id) REFERENCES subwave_shape_items(id, tracking_run_id) ON DELETE RESTRICT,
    FOREIGN KEY (interpretation_candidate_id, tracking_run_id, key_id) REFERENCES subwave_candidate_observations(id, tracking_run_id, key_id) ON DELETE RESTRICT,
    FOREIGN KEY (first_completion_id, tracking_run_id, key_id) REFERENCES subwave_first_completions(id, tracking_run_id, key_id) ON DELETE RESTRICT,
    UNIQUE (shape_item_id, key_id),
    CHECK (is_source = 1 OR is_related = 1),
    CHECK (is_source = 0 OR first_completion_id IS NOT NULL)
);
CREATE TABLE subwave_tracking_items (
    id INTEGER PRIMARY KEY,
    tracking_run_id INTEGER NOT NULL,
    aggregation_run_id INTEGER NOT NULL,
    key_id INTEGER NOT NULL,
    first_completion_id INTEGER,
    last_candidate_id INTEGER NOT NULL,
    disposition TEXT NOT NULL CHECK (disposition IN ('ADOPTED','EXCLUDED')),
    exclusion_reasons_json TEXT NOT NULL,
    revisions INTEGER NOT NULL CHECK (revisions >= 0),
    reopenings INTEGER NOT NULL CHECK (reopenings >= 0),
    reappearances INTEGER NOT NULL CHECK (reappearances >= 0),
    detail_json TEXT NOT NULL,
    FOREIGN KEY (aggregation_run_id, tracking_run_id) REFERENCES subwave_aggregation_runs(id, tracking_run_id) ON DELETE RESTRICT,
    FOREIGN KEY (first_completion_id, tracking_run_id, key_id) REFERENCES subwave_first_completions(id, tracking_run_id, key_id) ON DELETE RESTRICT,
    FOREIGN KEY (last_candidate_id, tracking_run_id, key_id) REFERENCES subwave_candidate_observations(id, tracking_run_id, key_id) ON DELETE RESTRICT,
    UNIQUE (aggregation_run_id, key_id),
    CHECK (disposition != 'ADOPTED' OR first_completion_id IS NOT NULL)
);
CREATE INDEX subwave_candidates_key ON subwave_candidate_observations(tracking_run_id, key_id, observation_id);
CREATE INDEX subwave_events_observation ON subwave_events(tracking_run_id, observation_id, event_sequence_no);
CREATE INDEX subwave_shapes_selection ON subwave_shape_items(aggregation_run_id, period_bucket, disposition, label);
CREATE INDEX subwave_tracking_selection ON subwave_tracking_items(aggregation_run_id, disposition);
CREATE TRIGGER subwave_first_completion_immutable BEFORE UPDATE ON subwave_first_completions
BEGIN SELECT RAISE(ABORT, 'first completion is immutable'); END;
PRAGMA application_id = 0x454C5357;
PRAGMA user_version = 1;
COMMIT;
