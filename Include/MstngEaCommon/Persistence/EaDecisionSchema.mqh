//+------------------------------------------------------------------+
//|                                             EaDecisionSchema.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_DECISION_SCHEMA_MQH
#define MSTNG_EA_DECISION_SCHEMA_MQH

/**
 * M5・M15・H1の判定テーブルで共通の列と制約を組み立てる。
 * 各DAOで固有列・制約を続けられるように末尾のカンマを含める。
 */
class EaDecisionSchema {
public:
    /**
     * 足時刻の列名を指定し、初期リスク上限までの共通列を返す。
     */
    static string columns(const string fromBarColumn) {
        string sql = "id INTEGER PRIMARY KEY AUTOINCREMENT,";
        sql += "run_id INTEGER NOT NULL,";
        sql += "context_key TEXT NOT NULL,";
        sql += "market_signal_key TEXT,";
        sql += "snapshot_hash TEXT NOT NULL,";
        sql += fromBarColumn + " INTEGER NOT NULL,";
        sql += "evaluated_server_time INTEGER NOT NULL,";
        sql += "created_at INTEGER NOT NULL,";
        sql += "signal_reference_time INTEGER,";
        sql += "decision TEXT NOT NULL,";
        sql += "reason_code TEXT NOT NULL,";
        sql += "signal_side TEXT,";
        sql += "is_judge_matched INTEGER NOT NULL,";
        sql += "signal_count INTEGER NOT NULL,";
        sql += "entry_count INTEGER NOT NULL,";
        sql += "is_entry_evaluated INTEGER NOT NULL,";
        sql += "is_strategy_entry INTEGER NOT NULL,";
        sql += "is_signal_consumed INTEGER NOT NULL,";
        sql += "spread_pips REAL,";
        sql += "requested_volume REAL,";
        sql += "initial_stop_loss REAL,";
        sql += "initial_risk_pips REAL,";
        sql += "max_initial_risk_pips REAL NOT NULL,";

        return sql;
    }

    /**
     * 判定・シグナル消費・エントリーの整合性制約を返す。
     */
    static string constraints() {
        string sql = "CHECK(decision IN ('SKIP', 'BUY', 'SELL')),";
        sql += "CHECK(is_judge_matched IN (0, 1)),";
        sql += "CHECK(is_entry_evaluated IN (0, 1)),";
        sql += "CHECK(is_strategy_entry IN (0, 1)),";
        sql += "CHECK(is_signal_consumed IN (0, 1)),";
        sql += "CHECK(entry_count = 1),";
        sql += "CHECK( (is_judge_matched = 0 AND signal_count = 0) OR (is_judge_matched = 1 AND signal_count >= 1) ),";
        sql += "CHECK( (signal_count = 1 AND is_signal_consumed = 1 AND is_entry_evaluated = 1) OR (signal_count <> 1 AND is_signal_consumed = 0 AND is_entry_evaluated = 0) ),";
        sql += "CHECK(is_strategy_entry = 0 OR is_entry_evaluated = 1),";
        sql += "CHECK( is_judge_matched = 0 OR ( signal_reference_time IS NOT NULL AND signal_reference_time > 0 AND signal_side IS NOT NULL AND signal_side IN ('BUY', 'SELL') ) ),";
        sql += "CHECK( decision = 'SKIP' OR ( is_strategy_entry = 1 AND is_signal_consumed = 1 AND decision = signal_side AND initial_stop_loss IS NOT NULL AND initial_stop_loss > 0.0 ) ),";

        return sql;
    }
};

#endif // MSTNG_EA_DECISION_SCHEMA_MQH
