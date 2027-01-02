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
 * 観測DBの保存先と年別管理。
 */
struct ElliotObservationDatabaseSettings {
    /** 解決済みの観測DB名。 */
    string databaseFileName;

    /** 共通フォルダの使用。 */
    bool useCommonFolder;

    /** 年別保存の指定。 */
    bool yearly;

    /** 年別保存の開始年。 */
    int firstYear;
};

/**
 * 観測の実行間隔と保存待ち設定。
 */
struct ElliotObservationSchedule {
    /** 観測間隔（秒）。 */
    int timerSeconds;

    /** DB再試行間隔（秒）。 */
    int retrySeconds;

    /** テスターの保存開始時刻。 */
    datetime testerSaveStartTime;

    /** 保存待ち件数の上限。 */
    int queueCapacity;
};

/**
 * 観測状態パネルの表示設定。
 */
struct ElliotObservationPanelSettings {
    /** パネルの表示。 */
    bool visible;

    /** 表示基準の角。 */
    ENUM_BASE_CORNER corner;

    /** 横方向の距離。 */
    int x;

    /** 縦方向の距離。 */
    int y;

    /** 詳細の表示。 */
    bool detailVisible;
};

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
        const ElliotObservationDatabaseSettings &fromDatabase, const ElliotObservationSchedule &fromSchedule,
        const ElliotObservationPanelSettings &fromPanel, const bool fromM5, const string fromCorrectionDatabase
    ) {
        if (!SetIndexBuffer(0, fromHiddenBuffer, INDICATOR_DATA)) {
            return INIT_FAILED;
        }

        if (!fromM5 && Util::isStrategyTester() && PeriodSeconds(_Period) > PeriodSeconds(PERIOD_H1)) {
            return INIT_PARAMETERS_INCORRECT;
        }

        int firstYear = 0;
        if (!DatabaseYear::configure(fromDatabase.yearly && !Util::isStrategyTester(),
                fromDatabase.firstYear, firstYear)) {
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

        int result = controller.initialize(fromDatabase.databaseFileName, fromDatabase.useCommonFolder,
            fromSchedule.timerSeconds, fromSchedule.retrySeconds, fromSchedule.testerSaveStartTime,
            fromSchedule.queueCapacity, fromM5, fromCorrectionDatabase, firstYear);
        if (result != INIT_SUCCEEDED) {
            if (fromM5) {
                Print("[ERROR] M5 Observation All initialization failed. ", controller.getStatus().message);
            }

            delete controller;

            return result;
        }

        // start以降は起動失敗時もイベント側がControllerを解放する。
        if (!fromEvents.start(controller, fromSchedule.timerSeconds, fromPanel.visible, fromPanel.corner,
                fromPanel.x, fromPanel.y, fromPanel.detailVisible, fromM5)) {
            return INIT_FAILED;
        }

        IndicatorSetString(INDICATOR_SHORTNAME, shortName);

        return INIT_SUCCEEDED;
    }
};

#endif // MSTNG_ELLIOT_OBSERVATION_INITIALIZER_MQH
