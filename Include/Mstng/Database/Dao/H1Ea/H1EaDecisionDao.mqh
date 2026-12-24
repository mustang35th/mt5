//+------------------------------------------------------------------+
//|                                              H1EaDecisionDao.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_DAO_H1EADECISIONDAO_MQH
#define MSTNG_DATABASE_DAO_H1EADECISIONDAO_MQH

#include <Mstng\Database\Dao\H1Ea\H1EaDbProfile.mqh>
#include <Mstng\Database\Dao\H1Ea\H1EaSql.mqh>
#include <Mstng\Database\Entity\H1Ea\H1EaDecisionEntity.mqh>
#include <MstngEaCommon\Persistence\EaDecisionFields.mqh>
#include <MstngEaCommon\Persistence\EaDecisionReader.mqh>

/**
 * H1 EA DecisionのSQL保存と読み取りを担当する。
 */
class H1EaDecisionDao {
public:
    /**
     * D1 EMA200専用列を含む列・整合制約を返す。
     */
    static string createSql() {
        string sql = "CREATE TABLE IF NOT EXISTS h1_ea_decisions (";
        sql += "id INTEGER PRIMARY KEY AUTOINCREMENT,";
        sql += "run_id INTEGER NOT NULL,";
        sql += "context_key TEXT NOT NULL,";
        sql += "market_signal_key TEXT,";
        sql += "snapshot_hash TEXT NOT NULL,";
        sql += "h1_bar_time INTEGER NOT NULL,";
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
        sql += "mn1_direction TEXT,";
        sql += "w1_direction TEXT,";
        sql += "d1_direction TEXT,";
        sql += "h4_direction TEXT,";
        sql += "h1_direction TEXT,";
        sql += "h1_wave_direction TEXT,";
        sql += "h1_elliot_label TEXT,";
        sql += "h4_elliot_label TEXT,";
        sql += "is_h1_wave_accepted INTEGER NOT NULL,";
        sql += "is_h4_wave_accepted INTEGER NOT NULL,";
        sql += "h1_gmma_trend_count INTEGER,";
        sql += "h1_gmma_cross_count INTEGER,";
        sql += "h1_ema200_direction TEXT,";
        sql += "h4_ema200_direction TEXT,";
        sql += "w1_ema200_direction TEXT,";
        sql += "h1_direction_alignment_mode TEXT NOT NULL,";
        sql += "is_h1_direction_alignment_passed INTEGER NOT NULL,";
        sql += "analysis_snapshot_text TEXT NOT NULL,";
        sql += " d1_ema200_direction TEXT CHECK(d1_ema200_direction IS NULL OR d1_ema200_direction IN ('BUY', 'SELL', 'NONE')),";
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
        sql += "CHECK(is_h1_wave_accepted IN (0,1)),";
        sql += "CHECK(is_h4_wave_accepted IN (0,1)),";
        sql += "CHECK(is_h1_direction_alignment_passed IN (0,1)),";
        sql += "FOREIGN KEY(run_id) REFERENCES h1_ea_runs(id) ON DELETE RESTRICT)";

        return sql;
    }

    /**
     * 移行前の41列schema原文を返す。旧schemaの厳密な照合にだけ使用する。
     */
    static string createLegacySql() {
        string sql = H1EaDecisionDao::createSql();
        StringReplace(sql, " d1_ema200_direction TEXT CHECK(d1_ema200_direction IS NULL OR d1_ema200_direction IN ('BUY', 'SELL', 'NONE')),", "");

        return sql;
    }

    /**
     * 旧列と制約を維持してD1専用列だけを末尾に追加するSQLを返す。
     */
    static string addD1ColumnSql() {
        return "ALTER TABLE h1_ea_decisions ADD COLUMN d1_ema200_direction TEXT CHECK(d1_ema200_direction IS NULL OR d1_ema200_direction IN ('BUY', 'SELL', 'NONE'))";
    }

    /**
     * テーブルおよび検索・一意索引を準備する。
     */
    static bool createTable(const int fromHandle) {
        if (!H1EaSql::execute(fromHandle, H1EaDecisionDao::createSql())) {
            return false;
        }

        if (!H1EaSql::execute(fromHandle, "CREATE UNIQUE INDEX IF NOT EXISTS idx_h1_ea_decisions_context_bar ON h1_ea_decisions(context_key, h1_bar_time);")) {
            return false;
        }

        if (!H1EaSql::execute(fromHandle, "CREATE UNIQUE INDEX IF NOT EXISTS idx_h1_ea_decisions_consumed_signal ON h1_ea_decisions( context_key, signal_reference_time, signal_side ) WHERE is_signal_consumed = 1;")) {
            return false;
        }

        if (!H1EaSql::execute(fromHandle, "CREATE INDEX IF NOT EXISTS idx_h1_ea_decisions_bar ON h1_ea_decisions(h1_bar_time, id);")) {
            return false;
        }

        if (!H1EaSql::execute(fromHandle, "CREATE INDEX IF NOT EXISTS idx_h1_ea_decisions_run_bar ON h1_ea_decisions(run_id, h1_bar_time, id);")) {
            return false;
        }

        if (!H1EaSql::execute(fromHandle, "CREATE INDEX IF NOT EXISTS idx_h1_ea_decisions_result_bar ON h1_ea_decisions(decision, h1_bar_time, id);")) {
            return false;
        }

        if (!H1EaSql::execute(fromHandle, "CREATE INDEX IF NOT EXISTS idx_h1_ea_decisions_reason_bar ON h1_ea_decisions(reason_code, h1_bar_time, id);")) {
            return false;
        }

        return true;
    }

    /**
     * 全列をSQLの固定順に列挙する。
     */
    static string columns() {
        return EaDecisionFields<H1EaDecisionEntity>::columns("h1_bar_time")
            + ",mn1_direction,w1_direction,d1_direction,h4_direction,h1_direction,h1_wave_direction,h1_elliot_label,h4_elliot_label,is_h1_wave_accepted,is_h4_wave_accepted,h1_gmma_trend_count,h1_gmma_cross_count,h1_ema200_direction,h4_ema200_direction,w1_ema200_direction,h1_direction_alignment_mode,is_h1_direction_alignment_passed,analysis_snapshot_text,d1_ema200_direction";
    }

    /**
     * SQL NULLをEntityの未取得値へ変換するSELECT列を返す。
     */
    static string selectColumns() {
        return EaDecisionFields<H1EaDecisionEntity>::selectColumns("h1_bar_time")
            + ",COALESCE(mn1_direction,''),COALESCE(w1_direction,''),COALESCE(d1_direction,''),COALESCE(h4_direction,''),COALESCE(h1_direction,''),COALESCE(h1_wave_direction,''),COALESCE(h1_elliot_label,''),COALESCE(h4_elliot_label,''),is_h1_wave_accepted,is_h4_wave_accepted,COALESCE(h1_gmma_trend_count,-2147483648),COALESCE(h1_gmma_cross_count,-2147483648),COALESCE(h1_ema200_direction,''),COALESCE(h4_ema200_direction,''),COALESCE(w1_ema200_direction,''),h1_direction_alignment_mode,is_h1_direction_alignment_passed,analysis_snapshot_text,COALESCE(d1_ema200_direction,'')";
    }

    /**
     * Entityの全保存値を固定順に生成する。
     */
    static string values(const H1EaDecisionEntity &fromEntity) {
        string values = EaDecisionFields<H1EaDecisionEntity>::values(fromEntity, fromEntity.h1BarTime);
        values += "," + H1EaSql::optionalText(fromEntity.mn1Direction);
        values += "," + H1EaSql::optionalText(fromEntity.w1Direction);
        values += "," + H1EaSql::optionalText(fromEntity.d1Direction);
        values += "," + H1EaSql::optionalText(fromEntity.h4Direction);
        values += "," + H1EaSql::optionalText(fromEntity.h1Direction);
        values += "," + H1EaSql::optionalText(fromEntity.h1WaveDirection);
        values += "," + H1EaSql::optionalText(fromEntity.h1ElliotLabel);
        values += "," + H1EaSql::optionalText(fromEntity.h4ElliotLabel);
        values += "," + IntegerToString((long)fromEntity.isH1WaveAccepted);
        values += "," + IntegerToString((long)fromEntity.isH4WaveAccepted);
        values += "," + H1EaSql::optionalLong(fromEntity.h1GmmaTrendCount, INT_MIN);
        values += "," + H1EaSql::optionalLong(fromEntity.h1GmmaCrossCount, INT_MIN);
        values += "," + H1EaSql::optionalText(fromEntity.h1Ema200Direction);
        values += "," + H1EaSql::optionalText(fromEntity.h4Ema200Direction);
        values += "," + H1EaSql::optionalText(fromEntity.w1Ema200Direction);
        values += "," + H1EaSql::text(fromEntity.h1DirectionAlignmentMode);
        values += "," + IntegerToString((long)fromEntity.isH1DirectionAlignmentPassed);
        values += "," + H1EaSql::text(fromEntity.analysisSnapshotText);
        values += "," + H1EaSql::optionalText(fromEntity.d1Ema200Direction);

        return values;
    }

    /**
     * 新規行を挿入し採番済みIDを返す。transactionは呼出元が管理する。
     */
    static bool insert(const int fromHandle, H1EaDecisionEntity &fromEntity) {
        H1EaDecisionEntity diagnostics = fromEntity;
        if (!H1EaDecisionDao::restoreEma200Diagnostics(diagnostics)
                || diagnostics.d1Ema200Direction != fromEntity.d1Ema200Direction
                || diagnostics.isEma200ConfirmationPassed != fromEntity.isEma200ConfirmationPassed
                || diagnostics.hasEma200ConfirmationDiagnostics != fromEntity.hasEma200ConfirmationDiagnostics) {
            return false;
        }

        string sql = "INSERT INTO h1_ea_decisions (" + H1EaDecisionDao::columns()
            + ") VALUES (" + H1EaDecisionDao::values(fromEntity) + ")";

        if (!H1EaSql::execute(fromHandle, sql)) {
            return false;
        }

        return H1EaSql::scalar(fromHandle, "SELECT last_insert_rowid()", fromEntity.id);
    }

    /**
     * 現在のSELECT行から全列を取得する。
     */
    static bool read(const int fromRequest, H1EaDecisionEntity &fromEntity) {
        fromEntity.reset();
        if (!EaDecisionFields<H1EaDecisionEntity>::read(fromRequest, fromEntity, fromEntity.h1BarTime)) {
            return false;
        }

        long integerValue = 0;
        if (!DatabaseColumnText(fromRequest, 23, fromEntity.mn1Direction)) {
            return false;
        }

        if (!DatabaseColumnText(fromRequest, 24, fromEntity.w1Direction)) {
            return false;
        }

        if (!DatabaseColumnText(fromRequest, 25, fromEntity.d1Direction)) {
            return false;
        }

        if (!DatabaseColumnText(fromRequest, 26, fromEntity.h4Direction)) {
            return false;
        }

        if (!DatabaseColumnText(fromRequest, 27, fromEntity.h1Direction)) {
            return false;
        }

        if (!DatabaseColumnText(fromRequest, 28, fromEntity.h1WaveDirection)) {
            return false;
        }

        if (!DatabaseColumnText(fromRequest, 29, fromEntity.h1ElliotLabel)) {
            return false;
        }

        if (!DatabaseColumnText(fromRequest, 30, fromEntity.h4ElliotLabel)) {
            return false;
        }

        if (!DatabaseColumnLong(fromRequest, 31, integerValue)) {
            return false;
        }

        fromEntity.isH1WaveAccepted = (bool)integerValue;
        if (!DatabaseColumnLong(fromRequest, 32, integerValue)) {
            return false;
        }

        fromEntity.isH4WaveAccepted = (bool)integerValue;
        if (!DatabaseColumnLong(fromRequest, 33, integerValue)) {
            return false;
        }

        fromEntity.h1GmmaTrendCount = (int)integerValue;
        if (!DatabaseColumnLong(fromRequest, 34, integerValue)) {
            return false;
        }

        fromEntity.h1GmmaCrossCount = (int)integerValue;
        if (!DatabaseColumnText(fromRequest, 35, fromEntity.h1Ema200Direction)) {
            return false;
        }

        if (!DatabaseColumnText(fromRequest, 36, fromEntity.h4Ema200Direction)) {
            return false;
        }

        if (!DatabaseColumnText(fromRequest, 37, fromEntity.w1Ema200Direction)) {
            return false;
        }

        if (!DatabaseColumnText(fromRequest, 38, fromEntity.h1DirectionAlignmentMode)) {
            return false;
        }

        if (!DatabaseColumnLong(fromRequest, 39, integerValue)) {
            return false;
        }

        fromEntity.isH1DirectionAlignmentPassed = (bool)integerValue;
        if (!DatabaseColumnText(fromRequest, 40, fromEntity.analysisSnapshotText)) {
            return false;
        }

        string savedD1Direction = "";
        if (!DatabaseColumnText(fromRequest, 41, savedD1Direction)
                || !H1EaDecisionDao::restoreEma200Diagnostics(fromEntity)) {
            return false;
        }

        return fromEntity.d1Ema200Direction == savedD1Direction;
    }

    /**
     * 一件を読み取る。0件とDB障害を区別して返す。
     */
    static bool load(const int fromHandle, const string fromWhere, H1EaDecisionEntity &fromEntity, bool &fromFound) {
        return EaDecisionReader<H1EaDbProfile, H1EaDecisionEntity, H1EaDecisionDao>::load(
            fromHandle, fromWhere, fromEntity, fromFound);
    }

    /**
     * 判定ハッシュと分析内容に加えてD1のEMA200方向も照合する。
     */
    static bool matchesSnapshot(const H1EaDecisionEntity &fromExisting, const H1EaDecisionEntity &fromCandidate) {
        return fromExisting.snapshotHash == fromCandidate.snapshotHash
            && fromExisting.analysisSnapshotText == fromCandidate.analysisSnapshotText
            && fromExisting.d1Ema200Direction == fromCandidate.d1Ema200Direction;
    }

    /**
     * 追加診断だけをCanonical Textから復元する。旧形式は未取得のまま維持する。
     * 新列の保存・読込と旧DB移行で同じ検証規則を使用する。
     */
    static bool restoreEma200Diagnostics(H1EaDecisionEntity &fromEntity) {
        fromEntity.d1Ema200Direction = "";
        fromEntity.isEma200ConfirmationPassed = false;
        fromEntity.hasEma200ConfirmationDiagnostics = false;
        string direction = "";
        string passed = "";
        bool hasDirection = false;
        bool hasPassed = false;
        if (!H1EaDecisionDao::readDiagnosticValue(fromEntity.analysisSnapshotText,
                "d1_ema200_direction", direction, hasDirection)
                || !H1EaDecisionDao::readDiagnosticValue(fromEntity.analysisSnapshotText,
                "is_ema200_confirmation_passed", passed, hasPassed)) {
            return false;
        }

        if (!hasDirection && !hasPassed) {
            return true;
        }

        if (!hasDirection || !hasPassed) {
            return false;
        }

        if (StringFind(fromEntity.analysisSnapshotText, "H1_EA_DECISION_V1|") != 0) {
            return false;
        }

        if (direction != "~" && direction != "BUY" && direction != "SELL" && direction != "NONE") {
            return false;
        }

        if (passed != "0" && passed != "1") {
            return false;
        }

        if (direction != "~") {
            fromEntity.d1Ema200Direction = direction;
        }
        fromEntity.isEma200ConfirmationPassed = passed == "1";
        fromEntity.hasEma200ConfirmationDiagnostics = true;

        return true;
    }

private:
    /**
     * 区切りとキーが完全一致した1項目だけを取得する。重複や値なしは拒否する。
     */
    static bool readDiagnosticValue(const string fromText, const string fromName,
            string &fromValue, bool &fromFound) {
        fromValue = "";
        fromFound = false;

        string key = "|" + fromName + "=";
        int position = StringFind(fromText, key);
        if (position < 0) {
            return true;
        }

        int valueStart = position + StringLen(key);
        if (StringFind(fromText, key, valueStart) >= 0) {
            return false;
        }

        int valueEnd = StringFind(fromText, "|", valueStart);
        if (valueEnd < 0) {
            valueEnd = StringLen(fromText);
        }
        if (valueEnd <= valueStart) {
            return false;
        }

        fromValue = StringSubstr(fromText, valueStart, valueEnd - valueStart);
        fromFound = true;

        return true;
    }
};

#endif
