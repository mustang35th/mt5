-- ELFW version 1: derived H4 evidence; original price payloads remain external.
-- Decimal values are canonical TEXT. Composite foreign keys isolate each Run.
BEGIN IMMEDIATE;
CREATE TABLE frame_sources (
 id INTEGER PRIMARY KEY, source_binding_hash TEXT NOT NULL UNIQUE,
 symbol TEXT NOT NULL, observation_timeframe INTEGER NOT NULL CHECK(observation_timeframe=16385),
 original_collection_id INTEGER NOT NULL, source_hash TEXT NOT NULL,
 period_start INTEGER NOT NULL, period_end_exclusive INTEGER NOT NULL CHECK(period_end_exclusive>period_start),
 expected_observations INTEGER NOT NULL CHECK(expected_observations>0),
 data_quality TEXT NOT NULL CHECK(data_quality IN ('READY','PARTIAL')),
 registration_status TEXT NOT NULL CHECK(registration_status IN ('BUILDING','READY')),
 metadata_json TEXT NOT NULL, path_hint TEXT NOT NULL
);
CREATE TABLE frame_source_observations (
 id INTEGER PRIMARY KEY, source_id INTEGER NOT NULL REFERENCES frame_sources(id),
 original_observation_id INTEGER NOT NULL, sequence_no INTEGER NOT NULL CHECK(sequence_no>0),
 anchor_time INTEGER NOT NULL, evaluated_time INTEGER, closed_bar_time INTEGER,
 source_status TEXT NOT NULL, validation_status TEXT NOT NULL CHECK(validation_status IN ('OK','ERROR')),
 error_code TEXT, error_detail TEXT, payload_version INTEGER NOT NULL CHECK(payload_version=1), payload_hash TEXT NOT NULL,
 UNIQUE(source_id,sequence_no), UNIQUE(source_id,original_observation_id), UNIQUE(source_id,anchor_time), UNIQUE(id,source_id)
);
CREATE TABLE frame_tracking_runs (
 id INTEGER PRIMARY KEY, source_id INTEGER NOT NULL REFERENCES frame_sources(id), run_hash TEXT NOT NULL UNIQUE,
 analysis_timeframe INTEGER NOT NULL CHECK(analysis_timeframe=16388),
 status TEXT NOT NULL CHECK(status IN ('BUILDING','READY','FAILED')),
 data_quality TEXT NOT NULL CHECK(data_quality IN ('READY','PARTIAL')),
 verification_level TEXT NOT NULL CHECK(verification_level IN ('INTERNAL','SOURCE_REPLAY')),
 last_committed_sequence_no INTEGER NOT NULL DEFAULT 0 CHECK(last_committed_sequence_no>=0),
 config_json TEXT NOT NULL, artifacts_json TEXT NOT NULL, verification_json TEXT, error_detail TEXT,
 UNIQUE(id,source_id), UNIQUE(id,analysis_timeframe),
 CHECK(status!='READY' OR (verification_level='SOURCE_REPLAY' AND verification_json IS NOT NULL))
);
CREATE TABLE frame_observations (
 id INTEGER PRIMARY KEY, run_id INTEGER NOT NULL, source_id INTEGER NOT NULL, observation_id INTEGER NOT NULL,
 status TEXT NOT NULL CHECK(status IN ('OK','GAP')), frame_current_bar_time INTEGER,
 base_json TEXT NOT NULL, snapshot_hash TEXT NOT NULL,
 FOREIGN KEY(run_id,source_id) REFERENCES frame_tracking_runs(id,source_id),
 FOREIGN KEY(observation_id,source_id) REFERENCES frame_source_observations(id,source_id),
 UNIQUE(run_id,observation_id), UNIQUE(id,run_id),
 CHECK((status='OK' AND frame_current_bar_time IS NOT NULL) OR (status='GAP' AND frame_current_bar_time IS NULL))
);
CREATE TABLE frame_parent_keys (
 id INTEGER PRIMARY KEY, run_id INTEGER NOT NULL, timeframe INTEGER NOT NULL,
 legacy_key TEXT NOT NULL, direction TEXT NOT NULL CHECK(direction IN ('UP','DOWN')),
 wave_number INTEGER NOT NULL CHECK(wave_number IN (1,3,5)), start_time INTEGER NOT NULL,
 FOREIGN KEY(run_id,timeframe) REFERENCES frame_tracking_runs(id,analysis_timeframe),
 UNIQUE(run_id,legacy_key), UNIQUE(run_id,timeframe,direction,wave_number,start_time), UNIQUE(id,run_id)
);
CREATE TABLE frame_parent_candidates (
 id INTEGER PRIMARY KEY, run_id INTEGER NOT NULL, frame_observation_id INTEGER NOT NULL, key_id INTEGER NOT NULL,
 source_interval_no INTEGER NOT NULL CHECK(source_interval_no>=0),
 start_time INTEGER NOT NULL, end_time INTEGER NOT NULL,
 start_price TEXT NOT NULL, end_price TEXT NOT NULL, pip_size TEXT NOT NULL, pips TEXT NOT NULL,
 is_complete INTEGER NOT NULL CHECK(is_complete IN (0,1)),
 leg_json TEXT NOT NULL, candidate_json TEXT NOT NULL, member_json TEXT NOT NULL,
 FOREIGN KEY(frame_observation_id,run_id) REFERENCES frame_observations(id,run_id),
 FOREIGN KEY(key_id,run_id) REFERENCES frame_parent_keys(id,run_id),
 UNIQUE(run_id,frame_observation_id,source_interval_no), UNIQUE(id,run_id,key_id),
 UNIQUE(id,run_id,key_id,frame_observation_id)
);
CREATE TABLE frame_parent_resolutions (
 id INTEGER PRIMARY KEY, run_id INTEGER NOT NULL, frame_observation_id INTEGER NOT NULL, key_id INTEGER NOT NULL,
 resolution_kind TEXT NOT NULL CHECK(resolution_kind IN ('SINGLE','COALESCED','CONFLICT')),
 resolution_json TEXT NOT NULL,
 FOREIGN KEY(frame_observation_id,run_id) REFERENCES frame_observations(id,run_id),
 FOREIGN KEY(key_id,run_id) REFERENCES frame_parent_keys(id,run_id),
 UNIQUE(run_id,frame_observation_id,key_id)
);
CREATE TABLE frame_subwave_keys (
 id INTEGER PRIMARY KEY, run_id INTEGER NOT NULL, timeframe INTEGER NOT NULL,
 legacy_key TEXT NOT NULL, parent_key_text TEXT NOT NULL, parent_key_id INTEGER,
 parent_number INTEGER NOT NULL CHECK(parent_number IN (1,3,5)), parent_start_time INTEGER NOT NULL,
 direction TEXT NOT NULL CHECK(direction IN ('UP','DOWN')), sub_label TEXT NOT NULL CHECK(sub_label IN ('i','iii','v')),
 start_time INTEGER NOT NULL,
 FOREIGN KEY(run_id,timeframe) REFERENCES frame_tracking_runs(id,analysis_timeframe),
 FOREIGN KEY(parent_key_id,run_id) REFERENCES frame_parent_keys(id,run_id),
 UNIQUE(run_id,legacy_key), UNIQUE(run_id,timeframe,direction,parent_number,parent_start_time,sub_label,start_time), UNIQUE(id,run_id)
);
CREATE TABLE frame_subwave_candidates (
 id INTEGER PRIMARY KEY, run_id INTEGER NOT NULL, frame_observation_id INTEGER NOT NULL, key_id INTEGER NOT NULL,
 ordinal INTEGER NOT NULL CHECK(ordinal>=0),
 start_time INTEGER NOT NULL, end_time INTEGER NOT NULL,
 start_price TEXT NOT NULL, end_price TEXT NOT NULL, pip_size TEXT NOT NULL, pips TEXT NOT NULL,
 is_complete INTEGER NOT NULL CHECK(is_complete IN (0,1)), candidate_json TEXT NOT NULL,
 FOREIGN KEY(frame_observation_id,run_id) REFERENCES frame_observations(id,run_id),
 FOREIGN KEY(key_id,run_id) REFERENCES frame_subwave_keys(id,run_id),
 UNIQUE(run_id,frame_observation_id,ordinal), UNIQUE(id,run_id,key_id), UNIQUE(id,run_id,key_id,frame_observation_id)
);
CREATE TABLE frame_events (
 id INTEGER PRIMARY KEY, run_id INTEGER NOT NULL, frame_observation_id INTEGER NOT NULL,
 event_sequence_no INTEGER NOT NULL, kind TEXT NOT NULL CHECK(kind IN ('PARENT','SUBWAVE')),
 event_type TEXT NOT NULL, parent_key_id INTEGER, subwave_key_id INTEGER,
 before_parent_id INTEGER, after_parent_id INTEGER, before_subwave_id INTEGER, after_subwave_id INTEGER,
 detail_json TEXT NOT NULL,
 FOREIGN KEY(frame_observation_id,run_id) REFERENCES frame_observations(id,run_id),
 FOREIGN KEY(parent_key_id,run_id) REFERENCES frame_parent_keys(id,run_id),
 FOREIGN KEY(subwave_key_id,run_id) REFERENCES frame_subwave_keys(id,run_id),
 FOREIGN KEY(before_parent_id,run_id,parent_key_id) REFERENCES frame_parent_candidates(id,run_id,key_id),
 FOREIGN KEY(after_parent_id,run_id,parent_key_id,frame_observation_id) REFERENCES frame_parent_candidates(id,run_id,key_id,frame_observation_id),
 FOREIGN KEY(before_subwave_id,run_id,subwave_key_id) REFERENCES frame_subwave_candidates(id,run_id,key_id),
 FOREIGN KEY(after_subwave_id,run_id,subwave_key_id,frame_observation_id) REFERENCES frame_subwave_candidates(id,run_id,key_id,frame_observation_id),
 UNIQUE(run_id,event_sequence_no),
 CHECK((kind='PARENT' AND subwave_key_id IS NULL AND before_subwave_id IS NULL AND after_subwave_id IS NULL
        AND ((event_type='GAP' AND parent_key_id IS NULL AND before_parent_id IS NULL AND after_parent_id IS NULL) OR (event_type!='GAP' AND parent_key_id IS NOT NULL)))
       OR (kind='SUBWAVE' AND subwave_key_id IS NOT NULL AND parent_key_id IS NULL AND before_parent_id IS NULL AND after_parent_id IS NULL))
);
CREATE TABLE frame_gaps (
 id INTEGER PRIMARY KEY, run_id INTEGER NOT NULL, frame_observation_id INTEGER NOT NULL,
 kind TEXT NOT NULL CHECK(kind IN ('PARENT','SUBWAVE')), ordinal INTEGER NOT NULL,
 lower_time INTEGER NOT NULL, upper_time INTEGER NOT NULL CHECK(upper_time>=lower_time),
 lower_inclusive INTEGER NOT NULL CHECK(lower_inclusive IN (0,1)), upper_inclusive INTEGER NOT NULL CHECK(upper_inclusive IN (0,1)),
 reason TEXT NOT NULL, detail_json TEXT NOT NULL,
 FOREIGN KEY(frame_observation_id,run_id) REFERENCES frame_observations(id,run_id), UNIQUE(run_id,kind,ordinal)
);
CREATE TABLE frame_identity_links (
 id INTEGER PRIMARY KEY, run_id INTEGER NOT NULL REFERENCES frame_tracking_runs(id),
 kind TEXT NOT NULL CHECK(kind IN ('PARENT','SUBWAVE')), ordinal INTEGER NOT NULL,
 detail_json TEXT NOT NULL, UNIQUE(run_id,kind,ordinal)
);
CREATE TABLE frame_first_completions (
 id INTEGER PRIMARY KEY, run_id INTEGER NOT NULL, frame_observation_id INTEGER NOT NULL,
 kind TEXT NOT NULL CHECK(kind IN ('PARENT','SUBWAVE')), parent_key_id INTEGER, subwave_key_id INTEGER,
 parent_candidate_id INTEGER, subwave_candidate_id INTEGER, completion_kind TEXT NOT NULL, detail_json TEXT NOT NULL,
 FOREIGN KEY(frame_observation_id,run_id) REFERENCES frame_observations(id,run_id),
 FOREIGN KEY(parent_candidate_id,run_id,parent_key_id,frame_observation_id) REFERENCES frame_parent_candidates(id,run_id,key_id,frame_observation_id),
 FOREIGN KEY(subwave_candidate_id,run_id,subwave_key_id,frame_observation_id) REFERENCES frame_subwave_candidates(id,run_id,key_id,frame_observation_id),
 UNIQUE(run_id,parent_key_id), UNIQUE(run_id,subwave_key_id), UNIQUE(id,run_id),
 CHECK((kind='PARENT' AND parent_key_id IS NOT NULL AND parent_candidate_id IS NOT NULL AND subwave_key_id IS NULL AND subwave_candidate_id IS NULL)
       OR (kind='SUBWAVE' AND subwave_key_id IS NOT NULL AND subwave_candidate_id IS NOT NULL AND parent_key_id IS NULL AND parent_candidate_id IS NULL))
);
CREATE TABLE frame_aggregation_runs (
 id INTEGER PRIMARY KEY, run_id INTEGER NOT NULL REFERENCES frame_tracking_runs(id),
 sample_type TEXT NOT NULL CHECK(sample_type IN ('PARENT_CONTINUOUS','SUBWAVE_SHAPE','SUBWAVE_CONTINUOUS')),
 parameters_hash TEXT NOT NULL, parameters_json TEXT NOT NULL,
 period_start INTEGER NOT NULL, period_end_exclusive INTEGER NOT NULL CHECK(period_end_exclusive>period_start),
 status TEXT NOT NULL CHECK(status IN ('BUILDING','READY','FAILED')), summary_json TEXT,
 UNIQUE(run_id,sample_type,parameters_hash), UNIQUE(id,run_id),
 CHECK(status!='READY' OR summary_json IS NOT NULL)
);
CREATE TABLE frame_aggregation_items (
 id INTEGER PRIMARY KEY, run_id INTEGER NOT NULL, aggregation_run_id INTEGER NOT NULL,
 ordinal INTEGER NOT NULL, sample_key TEXT NOT NULL, first_completion_id INTEGER,
 parent_key_id INTEGER, subwave_key_id INTEGER,
 disposition TEXT NOT NULL CHECK(disposition IN ('ADOPTED','EXCLUDED')),
 exclusion_reasons_json TEXT NOT NULL, gap_exposed INTEGER NOT NULL CHECK(gap_exposed IN (0,1)),
 gap_evidence_json TEXT NOT NULL, label TEXT NOT NULL, parent_number INTEGER NOT NULL CHECK(parent_number IN (0,1,3,5)),
 detail_json TEXT NOT NULL,
 FOREIGN KEY(aggregation_run_id,run_id) REFERENCES frame_aggregation_runs(id,run_id),
 FOREIGN KEY(first_completion_id,run_id) REFERENCES frame_first_completions(id,run_id),
 FOREIGN KEY(parent_key_id,run_id) REFERENCES frame_parent_keys(id,run_id),
 FOREIGN KEY(subwave_key_id,run_id) REFERENCES frame_subwave_keys(id,run_id),
 UNIQUE(aggregation_run_id,sample_key), UNIQUE(aggregation_run_id,ordinal), UNIQUE(id,run_id),
 CHECK(disposition!='ADOPTED' OR first_completion_id IS NOT NULL)
);
CREATE TABLE frame_shape_members (
 id INTEGER PRIMARY KEY, run_id INTEGER NOT NULL, aggregation_item_id INTEGER NOT NULL,
 subwave_key_id INTEGER NOT NULL, interpretation_candidate_id INTEGER NOT NULL, first_completion_id INTEGER,
 is_source INTEGER NOT NULL CHECK(is_source IN (0,1)),
 FOREIGN KEY(aggregation_item_id,run_id) REFERENCES frame_aggregation_items(id,run_id),
 FOREIGN KEY(interpretation_candidate_id,run_id,subwave_key_id) REFERENCES frame_subwave_candidates(id,run_id,key_id),
 FOREIGN KEY(first_completion_id,run_id) REFERENCES frame_first_completions(id,run_id),
 UNIQUE(aggregation_item_id,subwave_key_id)
);
CREATE TABLE frame_statistics (
 id INTEGER PRIMARY KEY, aggregation_run_id INTEGER NOT NULL REFERENCES frame_aggregation_runs(id),
 group_json TEXT NOT NULL, sample_count INTEGER NOT NULL CHECK(sample_count>=0),
 mean TEXT, median TEXT, p25 TEXT, p75 TEXT, p90 TEXT, minimum TEXT, maximum TEXT,
 UNIQUE(aggregation_run_id,group_json),
 CHECK((sample_count=0 AND mean IS NULL AND median IS NULL AND p25 IS NULL AND p75 IS NULL AND p90 IS NULL AND minimum IS NULL AND maximum IS NULL)
 OR (sample_count>0 AND mean IS NOT NULL AND median IS NOT NULL AND p25 IS NOT NULL AND p75 IS NOT NULL AND p90 IS NOT NULL AND minimum IS NOT NULL AND maximum IS NOT NULL))
);
CREATE INDEX frame_parent_history ON frame_parent_candidates(run_id,key_id,frame_observation_id);
CREATE INDEX frame_subwave_history ON frame_subwave_candidates(run_id,key_id,frame_observation_id);
CREATE INDEX frame_event_history ON frame_events(run_id,frame_observation_id,event_sequence_no);
CREATE INDEX frame_item_selection ON frame_aggregation_items(aggregation_run_id,disposition,label,parent_number);
CREATE TRIGGER frame_completion_update BEFORE UPDATE ON frame_first_completions BEGIN SELECT RAISE(ABORT,'first completion is immutable'); END;
CREATE TRIGGER frame_completion_delete BEFORE DELETE ON frame_first_completions BEGIN SELECT RAISE(ABORT,'first completion is immutable'); END;
PRAGMA application_id=0x454C4657;
PRAGMA user_version=1;
COMMIT;
