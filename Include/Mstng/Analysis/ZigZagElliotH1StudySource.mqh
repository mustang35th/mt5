//+------------------------------------------------------------------+
//|                                    ZigZagElliotH1StudySource.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_H1_STUDY_SOURCE_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_H1_STUDY_SOURCE_MQH

#include <Mstng\Analysis\ZigZagElliotH1StudyQueryService.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * H1研究の分析元Run選択と観測ストリームの検査を共有する。
 */
class ZigZagElliotH1StudySource {
public:
    /**
     * 指定Runを取得する。未指定時は候補が1件のときだけ選択する。
     * @param fromLogSelection 自動選択と複数候補の詳細を記録する場合true。
     */
    static bool selectRun(ZigZagElliotH1StudyQueryService &fromQueryService, const long fromRunId,
            ZigZagElliotH1StudySourceRunInfo &fromRunInfo, const bool fromLogSelection,
            Logger &fromLogger, const string fromMethodName) {
        fromRunInfo.reset();

        if (fromRunId > 0) {
            bool isFound = false;

            if (!fromQueryService.findRun(
                    fromRunId,
                    fromRunInfo,
                    isFound
                )) {
                fromLogger.error(fromMethodName, "Source Run read failed.");

                return false;
            }

            if (!isFound) {
                fromLogger.error(
                    fromMethodName,
                    StringFormat(
                        "Source Run was not found. runId=%I64d",
                        fromRunId
                    )
                );

                return false;
            }

            return true;
        }

        ZigZagElliotH1StudySourceRunInfo runInfos[];

        if (!fromQueryService.findRuns(runInfos)) {
            fromLogger.error(fromMethodName, "Source Run list read failed.");

            return false;
        }

        int runCount = ArraySize(runInfos);

        if (runCount != 1) {
            fromLogger.error(
                fromMethodName,
                StringFormat(
                    "sourceRunId=0 requires exactly one Run. count=%d",
                    runCount
                )
            );

            if (fromLogSelection) {
                for (int i = 0; i < runCount; i++) {
                    fromLogger.info(
                        fromMethodName,
                        StringFormat(
                            "Source Run candidate. runId=%I64d uid=%s status=%s",
                            runInfos[i].runId,
                            runInfos[i].runUid,
                            runInfos[i].status
                        )
                    );
                }
            }

            return false;
        }

        fromRunInfo = runInfos[0];
        if (fromLogSelection) {
            fromLogger.info(fromMethodName, StringFormat(
                "Source Run was selected automatically. runId=%I64d uid=%s", fromRunInfo.runId, fromRunInfo.runUid));
        }

        return true;
    }

    /**
     * 観測ストリームを取得し、全件がH1であることを確認する。
     * トランザクションの終了は呼び出し元で行う。
     */
    static bool loadStreams(ZigZagElliotH1StudyQueryService &fromQueryService, const long fromRunId,
            ZigZagElliotH1StudyStreamKey &fromStreams[], Logger &fromLogger,
            const string fromMethodName, const string fromTimeFrameLabel = "timeFrame") {
        if (!fromQueryService.findStreams(fromRunId, fromStreams)) {
            fromLogger.error(fromMethodName, "Observation Stream list read failed.");

            return false;
        }

        int streamCount = ArraySize(fromStreams);
        if (streamCount <= 0) {
            fromLogger.error(fromMethodName, "Source Run has no Observation Stream.");

            return false;
        }

        for (int i = 0; i < streamCount; i++) {
            if (fromStreams[i].anchorTimeFrame != PERIOD_H1) {
                fromLogger.error(fromMethodName, StringFormat(
                    "Non-H1 Stream is not supported. symbol=%s %s=%d", fromStreams[i].symbolName,
                    fromTimeFrameLabel, fromStreams[i].anchorTimeFrame));

                return false;
            }
        }

        return true;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_H1_STUDY_SOURCE_MQH
