//+------------------------------------------------------------------+
//|                            M5ObservationCorrectionSqlBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_CORRECTION_SQL_BUILDER_MQH
#define MSTNG_M5_OBSERVATION_CORRECTION_SQL_BUILDER_MQH

#include <Mstng\Common\M5BarInterval.mqh>
#include <Mstng\Database\Query\H1ObservationRepresentative.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>

/**
 * 保存観測の補正状態検索に使うSQLとバインド順を管理する。
 * 読取接続・クエリの解放と結果の反映は読取側で行う。
 */
class M5ObservationCorrectionSqlBuilder {
public:
    /**
     * Run別の既存索引で銘柄・時間足・時刻を絞り、リンクは主キーで参照する。
     * 同一観測への補正は後のIDを優先するため、IDの昇順で取得する。
     */
    static string build(const M5ObservationSummary &fromRecords[], const int fromSeconds) {
        return "SELECT o.bar_time,l.observation_run_id,l.observation_run_uid,l.observation_id,l.snapshot_hash,o.state,o.correction_time_frame "
            "FROM elliot_correction_runs r CROSS JOIN elliot_correction_observations o "
            "CROSS JOIN elliot_correction_observation_links l "
            "WHERE r.source_mode=? AND ((r.schema_version=1 AND r.source_mode='TESTER') OR r.schema_version=2) "
            "AND o.run_id=r.id AND o.symbol_name=? AND o.time_frame=5 AND o.bar_time BETWEEN ? AND ? "
            "AND l.correction_id=o.id AND l.observation_database=? AND l.observation_common=?"
            + openingFilter(fromRecords, fromSeconds) + " ORDER BY o.id";
    }

    /**
     * 表示枠の両端を含め、通常観測DBと共通フォルダー区分まで一致させる。
     */
    static bool bind(const int fromRequest, const M5ObservationSummary &fromRecords[],
            const string fromMode, const string fromSymbol, const string fromObservationFile, const bool fromCommon) {
        int count = ArraySize(fromRecords);
        if (count == 0) {
            return false;
        }

        return DatabaseBind(fromRequest, 0, fromMode) && DatabaseBind(fromRequest, 1, fromSymbol)
            && DatabaseBind(fromRequest, 2, (long)fromRecords[0].barTime)
            && DatabaseBind(fromRequest, 3, (long)fromRecords[count - 1].barTime)
            && DatabaseBind(fromRequest, 4, fromObservationFile) && DatabaseBind(fromRequest, 5, (int)fromCommon);
    }

private:
    /**
     * 上位足は結合済みの観測配列から記録のある開始時刻だけを検索する。
     * 数値化した足時刻だけを追加し、銘柄やファイル名は従来通りバインドする。
     */
    static string openingFilter(const M5ObservationSummary &fromRecords[], const int fromSeconds) {
        if (fromSeconds <= M5_BAR_SECONDS) {
            return "";
        }

        string times = "";
        int count = ArraySize(fromRecords);
        for (int i = 0; i < count; i++) {
            int index = H1ObservationRepresentative::hourRepresentativeIndex(fromRecords, i, fromSeconds);
            if (index < 0 || fromRecords[index].id <= 0 || fromRecords[index].barTime <= 0) {
                continue;
            }

            if (times != "") {
                times += ",";
            }

            times += IntegerToString((long)fromRecords[index].barTime);
        }

        if (times == "") {
            return " AND 0";
        }

        return " AND o.bar_time IN (" + times + ")";
    }
};

#endif // MSTNG_M5_OBSERVATION_CORRECTION_SQL_BUILDER_MQH
