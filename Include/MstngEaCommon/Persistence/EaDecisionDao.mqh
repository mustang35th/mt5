//+------------------------------------------------------------------+
//|                                                EaDecisionDao.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_PERSISTENCE_EADECISIONDAO_MQH
#define MSTNGEACOMMON_PERSISTENCE_EADECISIONDAO_MQH

#include <MstngEaCommon\Persistence\EaDecisionFields.mqh>
#include <MstngEaCommon\Persistence\EaSql.mqh>

/**
 * M5・M15 EA DecisionのSQL保存と読み取りを担当する。
 */
template<typename Profile, typename DecisionEntity>
class EaDecisionDao {
public:
    /**
     * 判定コアと診断文字列の列・整合制約を返す。
     */
    static string createSql() {
        string sql = "CREATE TABLE IF NOT EXISTS " + Profile::decisions() + " (";
        sql += "id INTEGER PRIMARY KEY AUTOINCREMENT,";
        sql += "run_id INTEGER NOT NULL,";
        sql += "context_key TEXT NOT NULL,";
        sql += "market_signal_key TEXT,";
        sql += "snapshot_hash TEXT NOT NULL,";
        sql += "bar_time INTEGER NOT NULL,";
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
        sql += "analysis_snapshot_text TEXT NOT NULL,";
        sql += "CHECK(decision IN ('SKIP', 'BUY', 'SELL')),";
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
        sql += "FOREIGN KEY(run_id) REFERENCES " + Profile::runs() + "(id) ON DELETE RESTRICT)";

        return sql;
    }

    /**
     * schema作成と厳密照合で共用する索引定義を返す。
     */
    static bool indexSql(string &fromSql[]) {
        if (ArrayResize(fromSql, 6) != 6) {
            return false;
        }

        fromSql[0] = "CREATE UNIQUE INDEX IF NOT EXISTS idx_" + Profile::decisions() + "_context_bar ON " + Profile::decisions() + "(context_key, bar_time);";
        fromSql[1] = "CREATE UNIQUE INDEX IF NOT EXISTS idx_" + Profile::decisions() + "_consumed_signal ON " + Profile::decisions() + "( context_key, signal_reference_time, signal_side ) WHERE is_signal_consumed = 1;";
        fromSql[2] = "CREATE INDEX IF NOT EXISTS idx_" + Profile::decisions() + "_bar ON " + Profile::decisions() + "(bar_time, id);";
        fromSql[3] = "CREATE INDEX IF NOT EXISTS idx_" + Profile::decisions() + "_run_bar ON " + Profile::decisions() + "(run_id, bar_time, id);";
        fromSql[4] = "CREATE INDEX IF NOT EXISTS idx_" + Profile::decisions() + "_result_bar ON " + Profile::decisions() + "(decision, bar_time, id);";
        fromSql[5] = "CREATE INDEX IF NOT EXISTS idx_" + Profile::decisions() + "_reason_bar ON " + Profile::decisions() + "(reason_code, bar_time, id);";

        return true;
    }

    /**
     * 全列をSQLの固定順に列挙する。
     */
    static string columns() {
        return EaDecisionFields<DecisionEntity>::columns("bar_time")
            + ",analysis_snapshot_text";
    }

    /**
     * SQL NULLをEntityの未取得値へ変換するSELECT列を返す。
     */
    static string selectColumns() {
        return EaDecisionFields<DecisionEntity>::selectColumns("bar_time")
            + ",analysis_snapshot_text";
    }

    /**
     * Entityの全保存値を固定順に生成する。
     */
    static string values(const DecisionEntity &fromEntity) {
        string values = EaDecisionFields<DecisionEntity>::values(fromEntity, fromEntity.barTime);
        values += "," + EaSql::text(fromEntity.analysisSnapshotText);

        return values;
    }

    /**
     * 新規行を挿入し採番済みIDを返す。transactionは呼出元が管理する。
     */
    static bool insert(const int fromHandle, DecisionEntity &fromEntity) {
        if (StringFind(fromEntity.analysisSnapshotText, Profile::label() + "_EA_DECISION_V1|") != 0) {
            return false;
        }

        string sql = "INSERT INTO " + Profile::decisions() + " (" + columns()
            + ") VALUES (" + values(fromEntity) + ")";
        if (!EaSql::execute(fromHandle, sql)) {
            return false;
        }

        return EaSql::scalar(fromHandle, "SELECT last_insert_rowid()", fromEntity.id);
    }

    /**
     * 現在のSELECT行から全列を取得する。
     */
    static bool read(const int fromRequest, DecisionEntity &fromEntity) {
        fromEntity.reset();
        if (!EaDecisionFields<DecisionEntity>::read(fromRequest, fromEntity, fromEntity.barTime)) {
            return false;
        }

        return DatabaseColumnText(fromRequest, 23, fromEntity.analysisSnapshotText)
            && StringFind(fromEntity.analysisSnapshotText, Profile::label() + "_EA_DECISION_V1|") == 0;
    }

    /**
     * 一件を読み取る。0件とDB障害を区別して返す。
     */
    static bool load(const int fromHandle, const string fromWhere, DecisionEntity &fromEntity, bool &fromFound) {
        fromFound = false;

        int request = DatabasePrepare(fromHandle, "SELECT " + selectColumns()
            + " FROM " + Profile::decisions() + " WHERE " + fromWhere + " LIMIT 1");
        if (request == INVALID_HANDLE) {
            return false;
        }

        ResetLastError();
        if (!DatabaseRead(request)) {
            int errorCode = GetLastError();
            DatabaseFinalize(request);
            return errorCode == ERR_DATABASE_NO_MORE_DATA;
        }

        bool success = read(request, fromEntity);
        DatabaseFinalize(request);
        fromFound = success;

        return success;
    }

};

#endif
