-- Parent identity V2 extension for a new raw-only research database copy.
-- Existing raw/table schemas and their provenance remain unchanged.
BEGIN IMMEDIATE;
CREATE TABLE wave_identity_schema (
    id INTEGER PRIMARY KEY CHECK (id=1),
    version INTEGER NOT NULL CHECK (version=2),
    schema_hash TEXT NOT NULL
);
CREATE TABLE wave_candidate_resolutions (
    id INTEGER PRIMARY KEY,
    tracking_run_id INTEGER NOT NULL,
    observation_id INTEGER NOT NULL,
    collection_id INTEGER NOT NULL,
    leg_id INTEGER NOT NULL,
    raw_candidate_count INTEGER NOT NULL CHECK (raw_candidate_count>0),
    logical_candidate_count INTEGER NOT NULL CHECK (logical_candidate_count>0 AND logical_candidate_count<=raw_candidate_count),
    resolution_kind TEXT NOT NULL CHECK (resolution_kind IN ('SINGLE','COALESCED','CONFLICT')),
    confirmed_state TEXT NOT NULL CHECK (confirmed_state IN ('CONFIRMED','UNCONFIRMED','MIXED')),
    members_json TEXT NOT NULL,
    FOREIGN KEY (tracking_run_id,collection_id) REFERENCES wave_tracking_runs(id,collection_id) ON DELETE RESTRICT,
    FOREIGN KEY (observation_id,collection_id) REFERENCES wave_observations(id,collection_id) ON DELETE RESTRICT,
    FOREIGN KEY (leg_id,tracking_run_id) REFERENCES wave_legs(id,tracking_run_id) ON DELETE RESTRICT,
    UNIQUE (tracking_run_id,observation_id,leg_id),
    CHECK ((resolution_kind='SINGLE' AND raw_candidate_count=1 AND logical_candidate_count=1)
        OR (resolution_kind='COALESCED' AND raw_candidate_count>1 AND logical_candidate_count=1)
        OR (resolution_kind='CONFLICT' AND logical_candidate_count>1))
);
COMMIT;
