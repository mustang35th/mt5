//+------------------------------------------------------------------+
//|                                 ElliotObservationInitializer.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_OBSERVATION_INITIALIZER_MQH
#define MSTNG_ELLIOT_OBSERVATION_INITIALIZER_MQH

#include <Mstng\Database\DatabaseYear.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\ElliotObservationEvents.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\H1ElliotObservationAllController.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\M5ElliotObservationAllController.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * M5・H1全通貨観測の起動とイベント処理への所有権移譲をまとめる。
 */
class ElliotObservationInitializer {
public:
    /**
     * M5固有の実行条件と補正DBの検査後に、観測と状態表示を開始する。
     */
    static int initialize(
        double &fromHiddenBuffer[], ElliotObservationEvents &fromEvents,
        const string fromDatabaseFileName, const bool fromUseCommonFolder,
        const int fromTimerSeconds, const int fromRetrySeconds, const datetime fromTesterSaveStartTime,
        const int fromQueueCapacity, const bool fromM5, const string fromCorrectionDatabase,
        const bool fromYearly, const int fromFirstYear,
        const bool fromVisible, const ENUM_BASE_CORNER fromCorner, const int fromX, const int fromY,
        const bool fromDetailVisible
    ) {
        if (!SetIndexBuffer(0, fromHiddenBuffer, INDICATOR_DATA)) {
            return INIT_FAILED;
        }

        if (!fromM5 && Util::isStrategyTester() && PeriodSeconds(_Period) > PeriodSeconds(PERIOD_H1)) {
            return INIT_PARAMETERS_INCORRECT;
        }

        int firstYear = 0;
        if (!DatabaseYear::configure(fromYearly && !Util::isStrategyTester(), fromFirstYear, firstYear)) {
            if (fromM5) {
                Print("[ERROR] M5 Observation All invalid start year.");
            }

            return INIT_PARAMETERS_INCORRECT;
        }

        ElliotObservationAllControllerBase *controller = NULL;
        string shortName = "ZigZag Elliott H1 Observation ALL";
        if (fromM5) {
            controller = new M5ElliotObservationAllController();
            shortName = "ZigZag Elliott M5 Observation ALL";
        } else {
            controller = new H1ElliotObservationAllController();
        }

        if (controller == NULL) {
            return INIT_FAILED;
        }

        int result = controller.initialize(fromDatabaseFileName, fromUseCommonFolder, fromTimerSeconds,
            fromRetrySeconds, fromTesterSaveStartTime, fromQueueCapacity, fromM5, fromCorrectionDatabase, firstYear);
        if (result != INIT_SUCCEEDED) {
            if (fromM5) {
                Print("[ERROR] M5 Observation All initialization failed. ", controller.getStatus().message);
            }

            delete controller;

            return result;
        }

        // start以降は起動失敗時もイベント側がControllerを解放する。
        if (!fromEvents.start(controller, fromTimerSeconds, fromVisible, fromCorner, fromX, fromY,
                fromDetailVisible, fromM5)) {
            return INIT_FAILED;
        }

        IndicatorSetString(INDICATOR_SHORTNAME, shortName);

        return INIT_SUCCEEDED;
    }
};

#endif // MSTNG_ELLIOT_OBSERVATION_INITIALIZER_MQH
