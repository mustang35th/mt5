//+------------------------------------------------------------------+
//|                           ZigZagElliotH1StudyConditionSource.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_H1STUDY_CONDITION_SOURCE_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_H1STUDY_CONDITION_SOURCE_MQH

#include <Mstng\Analysis\ZigZagElliotH1StudyQueryService.mqh>
#include <Mstng\Log\Logger.mqh>

/** 参照元H1推移DBファイル名。 */
input string sourceDatabaseFileName =
    "mstng-zigzag-elliot-h1-study-2024-2025-r1.sqlite";

/** 参照元Observation Run ID。0の場合は唯一のRunを自動選択する。 */
input long sourceRunId = 0;

/** 参照元DBをTerminal Common Filesから読み取る場合true。 */
input bool databaseUseCommonFolder = true;

/** 研究対象Episode開始JSTの下限。 */
input datetime studyFromJstTime = D'2024.01.01 00:00:00';

/** 研究対象Episode開始JSTの対象外上限。 */
input datetime studyToJstTime = D'2026.01.01 00:00:00';

/** 出力CSVファイル名。空の場合は参照元DB名とRun IDから生成する。 */
input string outputCsvFileName = "";

/** CSVをTerminal Common Filesへ出力する場合true。 */
input bool outputUseCommonFolder = true;

/** 進捗を出力する候補Entry件数間隔。 */
input int progressInterval = 10000;

/** 参照R1で期待する全候補Entry数。 */
const long conditionReferenceCandidateCount = 604365;

/** 参照R1で期待する全Outcome数。 */
const long conditionReferenceOutcomeCount = 2417460;

/**
 * ファイル名がCSV拡張子を持つか確認する。
 *
 * @param fromFileName 確認対象。
 * @return 末尾が.csvの場合true。
 */
bool isConditionCsvFileName(const string fromFileName) {
    int fileNameLength = StringLen(fromFileName);

    if (fileNameLength < 5) {
        return false;
    }

    return StringCompare(
        StringSubstr(fromFileName, fileNameLength - 4),
        ".csv",
        false
    ) == 0;
}

/**
 * Script入力を検証する。
 *
 * @param fromLogger ロガー。
 * @return 実行可能な場合true。
 */
bool validateConditionInputs(Logger &fromLogger) {
    if (sourceDatabaseFileName == "") {
        fromLogger.error(__FUNCTION__, "sourceDatabaseFileName is empty.");

        return false;
    }

    if (sourceRunId < 0) {
        fromLogger.error(__FUNCTION__, "sourceRunId must not be negative.");

        return false;
    }

    if (studyFromJstTime <= 0
            || studyToJstTime <= studyFromJstTime) {
        fromLogger.error(__FUNCTION__, "Study JST range is invalid.");

        return false;
    }

    if (outputCsvFileName != ""
            && !isConditionCsvFileName(outputCsvFileName)) {
        fromLogger.error(
            __FUNCTION__,
            "outputCsvFileName must have a .csv extension."
        );

        return false;
    }

    if (progressInterval <= 0) {
        fromLogger.error(__FUNCTION__, "progressInterval must be positive.");

        return false;
    }

    return true;
}

/**
 * 入力値に従って参照元Runを選択する。
 *
 * @param fromQueryService 参照元DB Query Service。
 * @param fromRunInfo 選択したRun情報。
 * @param fromLogger ロガー。
 * @return Runを選択できた場合true。
 */
bool selectConditionSourceRun(
    ZigZagElliotH1StudyQueryService &fromQueryService,
    ZigZagElliotH1StudySourceRunInfo &fromRunInfo,
    Logger &fromLogger
) {
    fromRunInfo.reset();

    if (sourceRunId > 0) {
        bool isFound = false;

        if (!fromQueryService.findRun(sourceRunId, fromRunInfo, isFound)) {
            fromLogger.error(__FUNCTION__, "Source Run read failed.");

            return false;
        }

        if (!isFound) {
            fromLogger.error(
                __FUNCTION__,
                StringFormat(
                    "Source Run was not found. runId=%I64d",
                    sourceRunId
                )
            );

            return false;
        }

        return true;
    }

    ZigZagElliotH1StudySourceRunInfo runInfos[];

    if (!fromQueryService.findRuns(runInfos)) {
        fromLogger.error(__FUNCTION__, "Source Run list read failed.");

        return false;
    }

    int runCount = ArraySize(runInfos);

    if (runCount != 1) {
        fromLogger.error(
            __FUNCTION__,
            StringFormat(
                "sourceRunId=0 requires exactly one Run. count=%d",
                runCount
            )
        );

        return false;
    }

    fromRunInfo = runInfos[0];

    return true;
}

/**
 * 集計に必要な参照元Run項目を検証する。
 *
 * @param fromReportName 診断用の帳票名。
 * @param fromRunInfo 参照元Run情報。
 * @param fromLogger ロガー。
 * @return 必須項目が利用可能な場合true。
 */
bool validateConditionSourceRun(
    const string fromReportName,
    ZigZagElliotH1StudySourceRunInfo &fromRunInfo,
    Logger &fromLogger
) {
    if (fromRunInfo.runId <= 0
            || fromRunInfo.runUid == ""
            || fromRunInfo.sourceMode == ""
            || fromRunInfo.sourceServer == ""
            || fromRunInfo.analysisVersion == "") {
        fromLogger.error(
            __FUNCTION__,
            "Source Run metadata required by condition " + fromReportName + " is incomplete."
        );

        return false;
    }

    if (fromRunInfo.status != "LEGACY"
            && fromRunInfo.status != "COMPLETED") {
        fromLogger.error(
            __FUNCTION__,
            "Source Run status is not eligible. status=" + fromRunInfo.status
        );

        return false;
    }

    return true;
}

/**
 * DBファイル名から自動CSV名用の識別子を作る。
 *
 * @return ファイル名として利用可能な識別子。
 */
string getConditionDatabaseToken() {
    string token = sourceDatabaseFileName;
    StringReplace(token, "mstng-zigzag-elliot-h1-study-", "");
    StringReplace(token, ".sqlite", "");
    StringReplace(token, ".db", "");
    StringReplace(token, "\\", "-");
    StringReplace(token, "/", "-");
    StringReplace(token, ":", "-");
    StringReplace(token, "*", "-");
    StringReplace(token, "?", "-");
    StringReplace(token, "\"", "-");
    StringReplace(token, "<", "-");
    StringReplace(token, ">", "-");
    StringReplace(token, "|", "-");
    StringReplace(token, ".", "-");

    if (StringLen(token) > 80) {
        token = StringSubstr(token, 0, 80);
    }

    if (token == "") {
        token = "source";
    }

    return token;
}

/**
 * 読み取りTransactionを安全にRollbackする。
 *
 * @param fromDatabaseHandle DBハンドル。
 * @param fromLogger ロガー。
 */
void rollbackConditionReadTransaction(
    const int fromDatabaseHandle,
    Logger &fromLogger
) {
    if (!DatabaseTransactionRollback(fromDatabaseHandle)) {
        fromLogger.error(__FUNCTION__, "Read transaction rollback failed.");
    }
}

/**
 * 現在の入力が既知の2024-2025 R1条件か判定する。
 *
 * @param fromRunId Source Run ID。
 * @return 参照DB名、Run ID、研究期間が一致する場合true。
 */
bool isConditionReferenceConfiguration(const long fromRunId) {
    return StringCompare(
            sourceDatabaseFileName,
            "mstng-zigzag-elliot-h1-study-2024-2025-r1.sqlite",
            false
        ) == 0
        && fromRunId == 1
        && studyFromJstTime == D'2024.01.01 00:00:00'
        && studyToJstTime == D'2026.01.01 00:00:00';
}

/**
 * 参照R1の条件別候補Entry期待値を取得する。
 *
 * @param fromRuleIndex 条件配列位置。
 * @param fromConfirmationIndex 確認本数配列位置。
 * @return 期待件数。範囲外の場合は-1。
 */
long getConditionReferenceCandidateCount(
    const int fromRuleIndex,
    const int fromConfirmationIndex
) {
    if (fromRuleIndex == 0) {
        if (fromConfirmationIndex == 0) {
            return 108344;
        }
        if (fromConfirmationIndex == 1) {
            return 83513;
        }
        if (fromConfirmationIndex == 2) {
            return 56778;
        }
    }

    if (fromRuleIndex == 1) {
        if (fromConfirmationIndex == 0) {
            return 73521;
        }
        if (fromConfirmationIndex == 1) {
            return 51375;
        }
        if (fromConfirmationIndex == 2) {
            return 31948;
        }
    }

    if (fromRuleIndex == 2) {
        if (fromConfirmationIndex == 0) {
            return 41133;
        }
        if (fromConfirmationIndex == 1) {
            return 26886;
        }
        if (fromConfirmationIndex == 2) {
            return 15154;
        }
    }

    if (fromRuleIndex == 3) {
        if (fromConfirmationIndex == 0) {
            return 22543;
        }
        if (fromConfirmationIndex == 1) {
            return 14343;
        }
        if (fromConfirmationIndex == 2) {
            return 7734;
        }
    }

    if (fromRuleIndex == 4) {
        if (fromConfirmationIndex == 0) {
            return 20626;
        }
        if (fromConfirmationIndex == 1) {
            return 12922;
        }
        if (fromConfirmationIndex == 2) {
            return 6873;
        }
    }

    if (fromRuleIndex == 5) {
        if (fromConfirmationIndex == 0) {
            return 15658;
        }
        if (fromConfirmationIndex == 1) {
            return 9823;
        }
        if (fromConfirmationIndex == 2) {
            return 5191;
        }
    }

    return -1;
}

#endif // MSTNG_ZIG_ZAG_ELLIOT_H1STUDY_CONDITION_SOURCE_MQH
