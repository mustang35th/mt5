//+------------------------------------------------------------------+
//|                                    ZigZagElliotOutcomeInputs.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_OUTCOME_INPUTS_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_OUTCOME_INPUTS_MQH

#include <Mstng\Log\Logger.mqh>

/**
 * 分析元と結果のDBを分け、指定Run IDを検査する。
 */
class ZigZagElliotOutcomeInputs {
public:
    /**
     * Run IDの0は各分析で扱う未指定値として許可する。
     */
    static bool validate(const string fromSourceDatabaseFileName, const string fromOutcomeDatabaseFileName,
            const long fromSourceRunId, Logger &fromLogger, const string fromMethodName) {
        if (fromSourceDatabaseFileName == "") {
            fromLogger.error(fromMethodName, "sourceDatabaseFileName is empty.");

            return false;
        }

        if (fromOutcomeDatabaseFileName == "") {
            fromLogger.error(fromMethodName, "outcomeDatabaseFileName is empty.");

            return false;
        }

        if (StringCompare(
                fromSourceDatabaseFileName,
                fromOutcomeDatabaseFileName,
                false
            ) == 0) {
            fromLogger.error(
                fromMethodName,
                "Source DB and Outcome DB must be different files."
            );

            return false;
        }

        if (fromSourceRunId < 0) {
            fromLogger.error(fromMethodName, "sourceRunId must not be negative.");

            return false;
        }

        return true;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_OUTCOME_INPUTS_MQH
