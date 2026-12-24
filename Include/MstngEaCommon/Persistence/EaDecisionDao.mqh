//+------------------------------------------------------------------+
//|                                                EaDecisionDao.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGEACOMMON_PERSISTENCE_EADECISIONDAO_MQH
#define MSTNGEACOMMON_PERSISTENCE_EADECISIONDAO_MQH

#include <MstngEaCommon\Persistence\EaDecisionFields.mqh>
#include <MstngEaCommon\Persistence\EaDecisionReader.mqh>
#include <MstngEaCommon\Persistence\EaDecisionSchema.mqh>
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
        sql += EaDecisionSchema::columns(Profile::barTimeColumn());
        sql += "analysis_snapshot_text TEXT NOT NULL,";
        sql += EaDecisionSchema::constraints();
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
        return EaDecisionReader<Profile, DecisionEntity, EaDecisionDao<Profile, DecisionEntity> >::load(
            fromHandle, fromWhere, fromEntity, fromFound);
    }

    /**
     * 判定ハッシュと分析内容が同じ確定行だけを再利用する。
     */
    static bool matchesSnapshot(const DecisionEntity &fromExisting, const DecisionEntity &fromCandidate) {
        return fromExisting.snapshotHash == fromCandidate.snapshotHash
            && fromExisting.analysisSnapshotText == fromCandidate.analysisSnapshotText;
    }

};

#endif
