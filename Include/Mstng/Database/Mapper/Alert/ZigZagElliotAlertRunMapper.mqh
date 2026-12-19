//+------------------------------------------------------------------+
//|                                   ZigZagElliotAlertRunMapper.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

// 自動生成元: Scripts/Mstng/Database/Mapping/Alert/AlertRun.csv
// generate_alert_mappings.py で再生成する。

#ifndef MSTNG_DATABASE_MAPPER_ZIGZAG_ELLIOT_ALERT_RUN_MAPPER_MQH
#define MSTNG_DATABASE_MAPPER_ZIGZAG_ELLIOT_ALERT_RUN_MAPPER_MQH

#include <Mstng\Database\Core\SqliteColumnReader.mqh>
#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertRunEntity.mqh>

/**
 * 履歴復元用SELECTの列番号。
 */
enum ZigZagElliotAlertRunReadColumn {
    ZZE_ALERT_RUN_COL_ID = 0,
    ZZE_ALERT_RUN_COL_RUN_UID = 1,
    ZZE_ALERT_RUN_COL_SCHEMA_VERSION = 2,
    ZZE_ALERT_RUN_COL_SOURCE_MODE = 3,
    ZZE_ALERT_RUN_COL_SOURCE = 4,
    ZZE_ALERT_RUN_COL_SOURCE_SERVER = 5,
    ZZE_ALERT_RUN_COL_PROGRAM_NAME = 6,
    ZZE_ALERT_RUN_COL_PROGRAM_VERSION = 7,
    ZZE_ALERT_RUN_COL_STRATEGY = 8,
    ZZE_ALERT_RUN_COL_STRATEGY_VERSION = 9,
    ZZE_ALERT_RUN_COL_INPUT_TEXT = 10,
    ZZE_ALERT_RUN_COL_STARTED_AT = 11,
    ZZE_ALERT_RUN_COL_STARTED_AT_TEXT = 12
};

/**
 * アラート実行情報の保存列・バインドと履歴表示用の読込列・復元を管理する。
 * 読込時は履歴に必要な項目のみを復元し、未取得の項目は初期値のままにする。
 */
class ZigZagElliotAlertRunMapper {
public:
    /**
     * INSERTのバインド順に保存列を返す。
     */
    static string getInsertColumns() {
        string columns = "run_uid, schema_version, source_mode, source, program_name, program_version, strategy";
        columns += ", strategy_version, analysis_version, analysis_input_text, analysis_input_hash";
        columns += ", source_server, source_login, source_chart_id, terminal_build, tester_from, tester_to";
        columns += ", tester_model, input_text, input_hash, started_at, started_at_text, market_started_at";
        columns += ", market_started_at_text, created_at, created_at_text, status, evaluation_started_at";
        columns += ", last_completed_h1_bar_time, evaluated_h1_count, saved_alert_count, completed_at";
        columns += ", error_text";

        return columns;
    }

    /**
     * 保存列と同じ順にバインドする。
     */
    static bool bindEntity(
        const int fromRequestHandle,
        ZigZagElliotAlertRunEntity &fromEntity
    ) {
        int index = 0;
        bool isBound = true;
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.runUid)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.schemaVersion)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.sourceMode)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.source)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.programName)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.programVersion);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.strategy)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.strategyVersion)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.analysisVersion)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.analysisInputText)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.analysisInputHash)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.sourceServer);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.sourceLogin)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.sourceChartId)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.terminalBuild)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.testerFrom)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.testerTo)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.testerModel);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.inputText)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.inputHash)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.startedAt)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.startedAtText)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.marketStartedAt)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.marketStartedAtText);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.createdAt)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.createdAtText)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.status)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.evaluationStartedAt)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.lastCompletedH1BarTime)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.evaluatedH1Count);
        }
        if (isBound) {
            isBound = DatabaseBind(fromRequestHandle, index++, fromEntity.savedAlertCount)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.completedAt)
                && DatabaseBind(fromRequestHandle, index++, fromEntity.errorText);
        }

        return isBound && index == 33;
    }

    /**
     * 履歴の読取列を固定順で取得する。
     */
    static string getSelectColumns() {
        return "id,run_uid,schema_version,source_mode,source,source_server,program_name,program_version"
            + ",strategy,strategy_version,input_text,started_at,started_at_text";
    }

    /**
     * 必須列の型と値を確認して履歴を復元する。
     */
    static bool readEntity(const int fromRequest, ZigZagElliotAlertRunEntity &fromEntity) {
        ZeroMemory(fromEntity);

        return SqliteColumnReader::readLongValue(fromRequest, ZZE_ALERT_RUN_COL_ID, fromEntity.id)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_RUN_COL_RUN_UID, fromEntity.runUid)
            && SqliteColumnReader::readIntValue(fromRequest, ZZE_ALERT_RUN_COL_SCHEMA_VERSION, fromEntity.schemaVersion)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_RUN_COL_SOURCE_MODE, fromEntity.sourceMode)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_RUN_COL_SOURCE, fromEntity.source)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_RUN_COL_SOURCE_SERVER, fromEntity.sourceServer)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_RUN_COL_PROGRAM_NAME, fromEntity.programName)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_RUN_COL_PROGRAM_VERSION, fromEntity.programVersion)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_RUN_COL_STRATEGY, fromEntity.strategy)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_RUN_COL_STRATEGY_VERSION, fromEntity.strategyVersion)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_RUN_COL_INPUT_TEXT, fromEntity.inputText)
            && SqliteColumnReader::readTimeValue(fromRequest, ZZE_ALERT_RUN_COL_STARTED_AT, fromEntity.startedAt)
            && SqliteColumnReader::readTextValue(fromRequest, ZZE_ALERT_RUN_COL_STARTED_AT_TEXT, fromEntity.startedAtText);
    }
};

#endif // MSTNG_DATABASE_MAPPER_ZIGZAG_ELLIOT_ALERT_RUN_MAPPER_MQH
