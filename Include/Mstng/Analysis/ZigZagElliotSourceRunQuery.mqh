//+------------------------------------------------------------------+
//|                                   ZigZagElliotSourceRunQuery.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ANALYSIS_ZIGZAG_ELLIOT_SOURCE_RUN_QUERY_MQH
#define MSTNG_ANALYSIS_ZIGZAG_ELLIOT_SOURCE_RUN_QUERY_MQH

#include <Mstng\Analysis\ZigZagElliotQueryLog.mqh>
#include <Mstng\Database\Core\SqliteLookup.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * エントリー評価・H1推移研究の分析元Runを一覧またはIDで取得する。
 * 共通項目を検査し、検索条件と追加の検査は分析ごとに行う。
 */
class ZigZagElliotSourceRunQuery {
public:
    /**
     * Runメタデータが最低限の整合性を満たすか判定する。
     *
     * @param fromInfo 判定対象。
     * @return 利用可能な場合true。
     */
    template<typename RunInfo>
    static bool isSourceRunInfoValid(RunInfo &fromInfo) {
        return fromInfo.runId > 0
            && fromInfo.runUid != ""
            && fromInfo.schemaVersion > 0
            && fromInfo.sourceMode != ""
            && fromInfo.source != ""
            && fromInfo.programName != ""
            && fromInfo.strategy != "";
    }

    /**
     * 取得済みのRunを照合し、検査に失敗した場合は取得先を初期状態に戻す。
     * 各研究に固有の必須項目とログ文言は呼び出し側が指定する。
     */
    template<typename RunInfo>
    static bool acceptRun(const long fromRunId, RunInfo &fromInfo, const bool fromMetadataValid,
            bool &fromIsFound, Logger &fromLogger, const string fromMethodName, const string fromErrorFormat) {
        fromIsFound = fromMetadataValid && fromInfo.runId == fromRunId;
        if (!fromIsFound) {
            fromInfo.reset();
            fromLogger.error(fromMethodName, StringFormat(fromErrorFormat, fromRunId));
        }

        return fromIsFound;
    }

    /**
     * 一覧の次のRunを取得する。終端とエラーを区別し、要求の解放は呼び出し側で行う。
     */
    template<typename RunInfo>
    static bool readNext(const int fromRequest, RunInfo &fromInfo, bool &fromHasRow,
            Logger &fromLogger, const string fromMethodName) {
        fromInfo.reset();
        ResetLastError();
        fromHasRow = DatabaseReadBind(fromRequest, fromInfo);
        int readErrorCode = GetLastError();
        if (fromHasRow) {
            return true;
        }

        if (readErrorCode == ERR_DATABASE_NO_MORE_DATA) {
            return true;
        }

        ZigZagElliotQueryLog::error(fromLogger, fromMethodName, "DatabaseReadBind", readErrorCode);

        return false;
    }

    /**
     * 研究ごとの検査を通過したRunだけを一覧に追加する。
     */
    template<typename RunInfo>
    static bool appendRun(RunInfo &fromInfos[], RunInfo &fromInfo, const bool fromValid,
            const int fromReserve, Logger &fromLogger, const string fromMethodName, const string fromInvalidMessage) {
        if (!fromValid) {
            fromLogger.error(fromMethodName, fromInvalidMessage);

            return false;
        }

        int infoIndex = ArraySize(fromInfos);
        if (ArrayResize(fromInfos, infoIndex + 1, fromReserve) != infoIndex + 1) {
            fromLogger.error(fromMethodName, StringFormat("ArrayResize failed. requested=%d", infoIndex + 1));

            return false;
        }

        fromInfos[infoIndex] = fromInfo;

        return true;
    }

    /**
     * 未該当は正常終了とし、DB操作失敗と区別する。呼出元は検索前に取得先を初期化する。
     */
    template<typename RunInfo>
    static bool readById(const int fromDatabaseHandle, const string fromSql, const long fromRunId,
            RunInfo &fromInfo, bool &fromFound, Logger &fromLogger, const string fromMethodName) {
        fromFound = false;
        int requestHandle = SqliteLookup::prepareBoundLong(fromDatabaseHandle, fromSql, fromRunId,
            fromLogger, fromMethodName);
        if (requestHandle == INVALID_HANDLE) {
            return false;
        }

        ResetLastError();
        fromFound = DatabaseReadBind(requestHandle, fromInfo);
        int readErrorCode = GetLastError();
        DatabaseFinalize(requestHandle);

        if (!fromFound) {
            fromInfo.reset();
            if (readErrorCode != ERR_DATABASE_NO_MORE_DATA) {
                fromLogger.error(fromMethodName, StringFormat("DatabaseReadBind failed. error=%d", readErrorCode));

                return false;
            }
        }

        return true;
    }
};

#endif // MSTNG_ANALYSIS_ZIGZAG_ELLIOT_SOURCE_RUN_QUERY_MQH
