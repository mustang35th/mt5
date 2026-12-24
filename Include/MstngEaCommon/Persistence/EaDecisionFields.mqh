//+------------------------------------------------------------------+
//|                                             EaDecisionFields.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EA_DECISION_FIELDS_MQH
#define MSTNG_EA_DECISION_FIELDS_MQH

#include <MstngEaCommon\Persistence\EaSql.mqh>

/**
 * M5・M15・H1のDecisionに共通する初期値・先頭23列の並びとNULL変換を管理する。
 * 列23以降の形式とスナップショット検証は各DAOに残す。
 */
template<typename DecisionEntity>
class EaDecisionFields {
public:
    /**
     * 時間足で名前が異なる基準時刻とH1専用の診断項目は各Entityで初期化する。
     */
    static void reset(DecisionEntity &fromEntity) {
        fromEntity.id = 0;
        fromEntity.runId = 0;
        fromEntity.contextKey = "";
        fromEntity.marketSignalKey = "";
        fromEntity.snapshotHash = "";
        fromEntity.evaluatedServerTime = 0;
        fromEntity.createdAt = 0;
        fromEntity.signalReferenceTime = 0;
        fromEntity.decision = "SKIP";
        fromEntity.reasonCode = "";
        fromEntity.signalSide = "";
        fromEntity.isJudgeMatched = false;
        fromEntity.signalCount = 0;
        fromEntity.entryCount = 1;
        fromEntity.isEntryEvaluated = false;
        fromEntity.isStrategyEntry = false;
        fromEntity.isSignalConsumed = false;
        fromEntity.spreadPips = EMPTY_VALUE;
        fromEntity.requestedVolume = EMPTY_VALUE;
        fromEntity.initialStopLoss = 0.0;
        fromEntity.initialRiskPips = 0.0;
        fromEntity.maxInitialRiskPips = 0.0;
        fromEntity.analysisSnapshotText = "";
    }

    /**
     * INSERTの先頭23列。基準足の列名は各DAOの固定値を使う。
     */
    static string columns(const string fromBarColumn) {
        return "id,run_id,context_key,market_signal_key,snapshot_hash," + fromBarColumn
            + ",evaluated_server_time,created_at,signal_reference_time,decision,reason_code,signal_side,"
            + "is_judge_matched,signal_count,entry_count,is_entry_evaluated,is_strategy_entry,is_signal_consumed,spread_pips,requested_volume,initial_stop_loss,initial_risk_pips,max_initial_risk_pips";
    }

    /**
     * SELECTの先頭23列。基準足の列名は各DAOの固定値を使う。
     */
    static string selectColumns(const string fromBarColumn) {
        return "id,run_id,context_key,COALESCE(market_signal_key,''),snapshot_hash," + fromBarColumn
            + ",evaluated_server_time,created_at,COALESCE(signal_reference_time,0),decision,reason_code,COALESCE(signal_side,''),"
            + "is_judge_matched,signal_count,entry_count,is_entry_evaluated,is_strategy_entry,is_signal_consumed,"
            + "COALESCE(spread_pips,1.7976931348623157e308),COALESCE(requested_volume,1.7976931348623157e308),"
            + "COALESCE(initial_stop_loss,0.0),COALESCE(initial_risk_pips,0.0),max_initial_risk_pips";
    }

    /**
     * 基準足の時刻を含め、最大初期リスクまでを列順でSQL値に変換する。
     */
    static string values(const DecisionEntity &fromEntity, const long fromBarTime) {
        string values = "";
        values += "NULL";
        values += "," + IntegerToString((long)fromEntity.runId);
        values += "," + EaSql::text(fromEntity.contextKey);
        values += "," + EaSql::optionalText(fromEntity.marketSignalKey);
        values += "," + EaSql::text(fromEntity.snapshotHash);
        values += "," + IntegerToString(fromBarTime);
        values += "," + IntegerToString((long)fromEntity.evaluatedServerTime);
        values += "," + IntegerToString((long)fromEntity.createdAt);
        values += "," + EaSql::optionalLong(fromEntity.signalReferenceTime, 0);
        values += "," + EaSql::text(fromEntity.decision);
        values += "," + EaSql::text(fromEntity.reasonCode);
        values += "," + EaSql::optionalText(fromEntity.signalSide);
        values += "," + IntegerToString((long)fromEntity.isJudgeMatched);
        values += "," + IntegerToString((long)fromEntity.signalCount);
        values += "," + IntegerToString((long)fromEntity.entryCount);
        values += "," + IntegerToString((long)fromEntity.isEntryEvaluated);
        values += "," + IntegerToString((long)fromEntity.isStrategyEntry);
        values += "," + IntegerToString((long)fromEntity.isSignalConsumed);
        values += "," + EaSql::real(fromEntity.spreadPips, EMPTY_VALUE);
        values += "," + EaSql::real(fromEntity.requestedVolume, EMPTY_VALUE);
        values += "," + EaSql::real(fromEntity.initialStopLoss, 0.0);
        values += "," + EaSql::real(fromEntity.initialRiskPips, 0.0);
        values += "," + EaSql::real(fromEntity.maxInitialRiskPips, 0.0);

        return values;
    }

    /**
     * 初期化済みの判定へ共通列を読み込む。列5は各DAOが指定した時刻フィールドへ格納する。
     */
    static bool read(const int fromRequest, DecisionEntity &fromEntity, long &fromBarTime) {
        long integerValue = 0;
        if (!DatabaseColumnLong(fromRequest, 0, fromEntity.id)) {
            return false;
        }

        if (!DatabaseColumnLong(fromRequest, 1, fromEntity.runId)) {
            return false;
        }

        if (!DatabaseColumnText(fromRequest, 2, fromEntity.contextKey)) {
            return false;
        }

        if (!DatabaseColumnText(fromRequest, 3, fromEntity.marketSignalKey)) {
            return false;
        }

        if (!DatabaseColumnText(fromRequest, 4, fromEntity.snapshotHash)) {
            return false;
        }

        if (!DatabaseColumnLong(fromRequest, 5, fromBarTime)) {
            return false;
        }

        if (!DatabaseColumnLong(fromRequest, 6, fromEntity.evaluatedServerTime)) {
            return false;
        }

        if (!DatabaseColumnLong(fromRequest, 7, fromEntity.createdAt)) {
            return false;
        }

        if (!DatabaseColumnLong(fromRequest, 8, fromEntity.signalReferenceTime)) {
            return false;
        }

        if (!DatabaseColumnText(fromRequest, 9, fromEntity.decision)) {
            return false;
        }

        if (!DatabaseColumnText(fromRequest, 10, fromEntity.reasonCode)) {
            return false;
        }

        if (!DatabaseColumnText(fromRequest, 11, fromEntity.signalSide)) {
            return false;
        }

        if (!DatabaseColumnLong(fromRequest, 12, integerValue)) {
            return false;
        }

        fromEntity.isJudgeMatched = (bool)integerValue;
        if (!DatabaseColumnLong(fromRequest, 13, integerValue)) {
            return false;
        }

        fromEntity.signalCount = (int)integerValue;
        if (!DatabaseColumnLong(fromRequest, 14, integerValue)) {
            return false;
        }

        fromEntity.entryCount = (int)integerValue;
        if (!DatabaseColumnLong(fromRequest, 15, integerValue)) {
            return false;
        }

        fromEntity.isEntryEvaluated = (bool)integerValue;
        if (!DatabaseColumnLong(fromRequest, 16, integerValue)) {
            return false;
        }

        fromEntity.isStrategyEntry = (bool)integerValue;
        if (!DatabaseColumnLong(fromRequest, 17, integerValue)) {
            return false;
        }

        fromEntity.isSignalConsumed = (bool)integerValue;
        if (!DatabaseColumnDouble(fromRequest, 18, fromEntity.spreadPips)) {
            return false;
        }

        if (!DatabaseColumnDouble(fromRequest, 19, fromEntity.requestedVolume)) {
            return false;
        }

        if (!DatabaseColumnDouble(fromRequest, 20, fromEntity.initialStopLoss)) {
            return false;
        }

        if (!DatabaseColumnDouble(fromRequest, 21, fromEntity.initialRiskPips)) {
            return false;
        }

        return DatabaseColumnDouble(fromRequest, 22, fromEntity.maxInitialRiskPips);
    }
};

#endif // MSTNG_EA_DECISION_FIELDS_MQH
