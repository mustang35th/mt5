//+------------------------------------------------------------------+
//|                                   ObservationCycleController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_OBSERVATION_CYCLE_CONTROLLER_MQH
#define MSTNG_ZZE_OBSERVATION_CYCLE_CONTROLLER_MQH

#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationDatabaseSession.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationLogFormat.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationSymbolState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationTesterSaveGate.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 巡回開始時の判断。間引きと状態通知が必要な停止を区別する。
 */
enum ObservationCycleAction {
    OBSERVATION_CYCLE_SKIP,
    OBSERVATION_CYCLE_REPORT,
    OBSERVATION_CYCLE_RUN
};

/**
 * H1・M5の巡回開始、TESTER保存開始と巡回後の保存可否を決める。
 * DB接続と保存待ちキューは呼出側で保持する。
 */
class ObservationCycleController {
public:
    /**
     * 接続先と書込権を確認してから、TESTER準備中の間引きを判定する。
     */
    static ObservationCycleAction prepareCycle(ObservationDatabaseSession &fromDatabase,
            ObservationTesterSaveGate &fromGate, const bool fromM5, Logger &fromLogger,
            int &lastExecutionMilliseconds) {
        if (fromDatabase.competingWriterDetected || fromDatabase.databaseRejected) {
            lastExecutionMilliseconds = 0;

            return OBSERVATION_CYCLE_REPORT;
        }

        if (!fromDatabase.ensureExecutionSource() || !fromDatabase.ensureWriterLock()) {
            return OBSERVATION_CYCLE_REPORT;
        }

        if (fromGate.shouldSkipM5TesterWarmup(fromM5, fromLogger)) {
            return OBSERVATION_CYCLE_SKIP;
        }

        return OBSERVATION_CYCLE_RUN;
    }

    /**
     * 全通貨の事前分析が揃った巡回に限り、再接続待ちを解除し再巡回を要求する。
     */
    static bool openTesterSaveGate(ObservationTesterSaveGate &fromGate, ObservationSymbolState &fromSymbols,
            const bool fromM5, Logger &fromLogger, ObservationDatabaseSession &fromDatabase) {
        if (!fromGate.tryOpenTesterSaveGate(fromSymbols, fromM5,
                ObservationLogFormat::getAnchorTimeFrameText(fromM5), fromLogger)) {
            return false;
        }

        fromDatabase.nextDatabaseRetryTime = 0;
        fromDatabase.lastDatabaseMessage = "";

        return true;
    }

    /**
     * 巡回中に取引サーバーが変わった場合は旧Runへの保存を止める。
     */
    static bool preparePersistence(ObservationDatabaseSession &fromDatabase,
            ObservationTesterSaveGate &fromGate, const datetime fromBatchTime) {
        if (!fromDatabase.ensureExecutionSource()) {
            return false;
        }

        if (!fromGate.isPersistenceAllowed()) {
            fromDatabase.lastDatabaseMessage = "TESTER保存開始前ウォームアップ";
            if (fromBatchTime >= fromGate.getStartTime()) {
                fromDatabase.lastDatabaseMessage = "全通貨のTESTER事前分析成功待ち";
            }

            return false;
        }

        fromDatabase.tryReconnectDatabaseIfDue();

        return true;
    }
};

#endif // MSTNG_ZZE_OBSERVATION_CYCLE_CONTROLLER_MQH
