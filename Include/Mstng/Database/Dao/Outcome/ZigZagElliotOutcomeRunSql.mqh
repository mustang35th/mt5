//+------------------------------------------------------------------+
//|                                    ZigZagElliotOutcomeRunSql.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_OUTCOME_RUN_SQL_MQH
#define MSTNG_ZIGZAG_ELLIOT_OUTCOME_RUN_SQL_MQH

/**
 * エントリー評価とH1推移研究で共通の分析元Run列を管理する。
 */
class ZigZagElliotOutcomeRunSql {
public:
    /**
     * Runキーと分析元16列をバインド順に返す。
     */
    static string sourceColumns() {
        string columns = "run_key, source_database_file_name, source_run_id,";
        columns += " source_run_uid, source_mode, source_server, source_login,";
        columns += " source_program_name, source_program_version,";
        columns += " source_strategy, source_strategy_version,";
        columns += " source_analysis_version, source_analysis_input_hash,";
        columns += " source_input_hash, source_tester_from, source_tester_to,";
        columns += " source_tester_model";

        return columns;
    }

    /**
     * Runキーの重複時に分析元を更新する。後続の集計項目との区切りを含む。
     */
    static string sourceUpdates() {
        string sql = " ON CONFLICT(run_key) DO UPDATE SET ";
        sql += "source_database_file_name = excluded.source_database_file_name,";
        sql += " source_run_id = excluded.source_run_id,";
        sql += " source_run_uid = excluded.source_run_uid,";
        sql += " source_mode = excluded.source_mode,";
        sql += " source_server = excluded.source_server,";
        sql += " source_login = excluded.source_login,";
        sql += " source_program_name = excluded.source_program_name,";
        sql += " source_program_version = excluded.source_program_version,";
        sql += " source_strategy = excluded.source_strategy,";
        sql += " source_strategy_version = excluded.source_strategy_version,";
        sql += " source_analysis_version = excluded.source_analysis_version,";
        sql += " source_analysis_input_hash = excluded.source_analysis_input_hash,";
        sql += " source_input_hash = excluded.source_input_hash,";
        sql += " source_tester_from = excluded.source_tester_from,";
        sql += " source_tester_to = excluded.source_tester_to,";
        sql += " source_tester_model = excluded.source_tester_model,";

        return sql;
    }
};

#endif // MSTNG_ZIGZAG_ELLIOT_OUTCOME_RUN_SQL_MQH
