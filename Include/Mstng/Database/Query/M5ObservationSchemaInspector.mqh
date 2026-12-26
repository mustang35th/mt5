//+------------------------------------------------------------------+
//|                                 M5ObservationSchemaInspector.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_SCHEMA_INSPECTOR_MQH
#define MSTNG_M5_OBSERVATION_SCHEMA_INSPECTOR_MQH

#include <Mstng\Database\Query\M5ObservationSqlBuilder.mqh>

/**
 * 保存M5観測の列構成と索引の適合性を確認する。
 * 必須列の不足は読込エラーとし、利用可能な索引を確認できない場合は索引指定を省く。
 */
class M5ObservationSchemaInspector {
public:
    /**
     * Run・観測・時間足の必須列を確認する。取得計測テーブルがない旧DBも受け付ける。
     */
    static bool validateColumns(const string fromRunColumns, const string fromObservationColumns,
            const string fromFrameColumns, const string fromMetricsColumns, string &fromError) {
        if (!M5ObservationSqlBuilder::hasColumns(fromRunColumns,
                "id,schema_version,strategy,strategy_version,source_mode,source_server,analysis_version,analysis_input_hash,analysis_input_text")
                || !M5ObservationSqlBuilder::hasColumns(fromObservationColumns,
                    "id,run_id,source_mode,source_server,symbol_name,anchor_time_frame,anchor_bar_time,capture_phase,analysis_version,analysis_input_hash,time_frame_count")
                || !M5ObservationSqlBuilder::hasColumns(fromFrameColumns,
                    "id,observation_id,time_frame,time_frame_order,is_anchor_time_frame,latest_elliot_label,latest_sub_elliot_index,latest_sub_elliot_label,is_wave_uptrend,is_buy,is_wave_confirmed,latest_point_time,latest_point_rate")
                || (fromMetricsColumns != "," && !M5ObservationSqlBuilder::hasColumns(fromMetricsColumns, "observation_id"))) {
            fromError = "M5観測DBの必須テーブル・列が不足しています。";

            return false;
        }

        return true;
    }

    /**
     * スキーマの確認時だけ、保存側のRun索引が全行を対象にrun_idで始まるか調べる。
     * 旧DBや索引情報を取得できない環境では、索引を指定せずに検索する。
     */
    static bool hasRunIndex(const int fromHandle) {
        return hasIndex(fromHandle,
            "SELECT 1 FROM pragma_index_list('zigzag_elliot_observations') i "
            "JOIN pragma_index_info(i.name) c ON c.seqno=0 AND c.name='run_id' "
            "WHERE i.name='idx_zigzag_elliot_observations_run_id' AND i.partial=0 LIMIT 1");
    }

    /**
     * 銘柄・基準足・時刻を順に検索できる全行索引か、スキーマ変更時だけ確認する。
     * 旧DB・部分索引・列順違い・取得失敗時は従来のSQLを使う。
     */
    static bool hasSymbolBarIndex(const int fromHandle) {
        return hasIndex(fromHandle,
            "SELECT 1 FROM pragma_index_list('zigzag_elliot_observations') i "
            "WHERE i.name='idx_zigzag_elliot_observations_mode_symbol_bar' AND i.partial=0 "
            "AND (SELECT group_concat(name,',') FROM (SELECT name FROM pragma_index_info(i.name) "
            "ORDER BY seqno LIMIT 4))='source_mode,symbol_name,anchor_time_frame,anchor_bar_time'");
    }

private:
    /**
     * 索引確認用の固定SQLを実行する。検索結果の有無にかかわらず準備済みの要求を解放する。
     */
    static bool hasIndex(const int fromHandle, const string fromSql) {
        int request = DatabasePrepare(fromHandle, fromSql);
        if (request == INVALID_HANDLE) {
            return false;
        }

        bool found = DatabaseRead(request);
        DatabaseFinalize(request);

        return found;
    }
};

#endif // MSTNG_M5_OBSERVATION_SCHEMA_INSPECTOR_MQH
