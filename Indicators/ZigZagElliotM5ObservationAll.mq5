//+------------------------------------------------------------------+
//|                                 ZigZagElliotM5ObservationAll.mq5 |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property indicator_chart_window
#property indicator_buffers 1
#property indicator_plots   1
#property indicator_label1  "M5ObservationAllHidden"
#property indicator_type1   DRAW_NONE

#include <Mstng\Database\DatabaseDestination.mqh>
#include <Mstng\Database\ZigZagElliotDatabaseDefaults.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotVersion.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotVersionLabel.mqh>
#include <Mstng\Indicator\ZigZagElliot\Correction\M5ObservationCorrectionSettings.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\ElliotObservationDefaults.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\ElliotObservationEvents.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\ElliotObservationInitializer.mqh>
#include <Mstng\Util\Util.mqh>

#property version   ZIGZAG_ELLIOT_M5_OBSERVATION_VERSION

input group "01 保存先（M5専用DB）"
/** LIVEでは常に標準DBを使用する。 */
input(name="テスターDB保存先") TesterDatabaseTarget testerDatabaseTarget = TESTER_DB_VERIFICATION;
/** 共通フォルダーへ保存する場合true。 */
input bool observationDatabaseUseCommonFolder = true;
/** LIVEの通常観測と補正の保存先を年別に切り替える。 */
const bool m5ObservationYearly = ZZE_DATABASE_YEARLY;
/** サーバー暦年での切替開始年。 */
const int m5ObservationFirstYear = ZZE_DATABASE_FIRST_YEAR;

input group "02 収集・再試行"
/** LIVEで28通貨のM5境界を確認する間隔秒。 */
input int observationTimerSeconds = ZZE_OBSERVATION_TIMER_SECONDS;
/** DB接続または保存失敗後の再試行間隔秒。 */
input int observationDatabaseRetrySeconds = ZZE_OBSERVATION_DB_RETRY_SECONDS;
/** 保存待ちSnapshot数。672件は28通貨で約2時間分。 */
input int observationQueueCapacity = ZZE_OBSERVATION_QUEUE_CAPACITY;

input group "03 TESTER"
/** 保存開始サーバー時刻。0は各通貨の初回成功から。JSTではない。 */
input datetime observationTesterSaveStartTime = 0;

/** LIVE補正DB。観測DB・TESTER補正DBとは分け、Common設定を共用する。 */
const string observationCorrectionLiveDatabaseFileName = ZZE_DATABASE_CORRECTION_LIVE;
/** TESTER補正DB。通常版と同じ標準名を使用する。 */
const string observationCorrectionDatabaseFileName = ZZE_DATABASE_CORRECTION_TEST;

input group "04 状態表示"
/** 実行状態パネルを表示する場合true。 */
input bool statusPanelVisible = ZZE_OBSERVATION_PANEL_VISIBLE;
/** 28通貨の状態・直近取得品質を表示する場合true。 */
input bool statusPanelDetailVisible = ZZE_OBSERVATION_DETAIL_VISIBLE;
/** パネル配置基準角。 */
input ENUM_BASE_CORNER statusPanelCorner = ZZE_OBSERVATION_PANEL_CORNER;
/** パネルX方向距離。 */
input int statusPanelXDistance = ZZE_OBSERVATION_PANEL_X;
/** パネルY方向距離。 */
input int statusPanelYDistance = ZZE_OBSERVATION_PANEL_Y;

/** 非表示バッファ。 */
double gHiddenBuffer[];

/** 全通貨観測イベントとパネルの管理。 */
ElliotObservationEvents gObservationEvents;

/** このチャートの稼働版表示。 */
ZigZagElliotVersionLabel gVersionLabel;

/**
 * インジケーターを初期化する。売買・アラート送信は行わない。
 *
 * @return 初期化結果。
 */
int OnInit() {
    if (MQLInfoInteger(MQL_OPTIMIZATION)
            || (Util::isStrategyTester()
                && PeriodSeconds(_Period) > PeriodSeconds(PERIOD_M5))) {
        Print("[ERROR] M5 Observation All requires tester M5 or lower; optimization is unsupported.");
        return INIT_PARAMETERS_INCORRECT;
    }

    bool tester = Util::isStrategyTester();
    string observationDatabaseFileName = DatabaseDestination::resolve(
        ZZE_DATABASE_M5_OBSERVATION, testerDatabaseTarget, tester);
    string testerCorrection = DatabaseDestination::resolve(
        observationCorrectionDatabaseFileName, testerDatabaseTarget, tester);
    string correctionDatabase;
    if (!M5ObservationCorrectionSettings::selectDatabase(observationDatabaseFileName,
            observationCorrectionLiveDatabaseFileName, testerCorrection, tester, correctionDatabase)) {
        Print("[ERROR] M5 correction requires separate observation, LIVE and TESTER database paths.");
        return INIT_PARAMETERS_INCORRECT;
    }

    DatabaseDestination::prepareWriter(testerDatabaseTarget, tester, observationDatabaseUseCommonFolder);

    ElliotObservationDatabaseSettings database = {
        observationDatabaseFileName, observationDatabaseUseCommonFolder, m5ObservationYearly, m5ObservationFirstYear
    };
    ElliotObservationSchedule schedule = {
        observationTimerSeconds, observationDatabaseRetrySeconds, observationTesterSaveStartTime, observationQueueCapacity
    };
    ElliotObservationPanelSettings panel = {
        statusPanelVisible, statusPanelCorner, statusPanelXDistance, statusPanelYDistance, statusPanelDetailVisible
    };

    int result = ElliotObservationInitializer::initialize(
        gHiddenBuffer, gObservationEvents, database, schedule, panel, true, correctionDatabase);
    if (result == INIT_SUCCEEDED) {
        gVersionLabel.show("ZigZagElliotM5ObservationAll", ZIGZAG_ELLIOT_M5_OBSERVATION_VERSION);
    }

    return result;
}

/**
 * 表示と収集リソースを解放する。
 *
 * @param fromReason 終了理由。
 */
void OnDeinit(const int fromReason) {
    gVersionLabel.destroy();
    gObservationEvents.destroy();
}

/**
 * TESTERの価格更新を通知し、LIVEではタイマー遅延時だけ巡回を補う。
 *
 * @param fromRatesTotal 全バー数。
 * @param fromPrevCalculated 前回計算済みバー数。
 * @param fromTime 時刻配列。
 * @param fromOpen 始値配列。
 * @param fromHigh 高値配列。
 * @param fromLow 安値配列。
 * @param fromClose 終値配列。
 * @param fromTickVolume ティック出来高配列。
 * @param fromVolume 出来高配列。
 * @param fromSpread スプレッド配列。
 * @return 次回計算用バー数。
 */
int OnCalculate(
    const int fromRatesTotal,
    const int fromPrevCalculated,
    const datetime &fromTime[],
    const double &fromOpen[],
    const double &fromHigh[],
    const double &fromLow[],
    const double &fromClose[],
    const long &fromTickVolume[],
    const long &fromVolume[],
    const int &fromSpread[]
) {
    return gObservationEvents.onCalculate(fromRatesTotal);
}

/**
 * LIVEのM5境界確認・解析・保存を実行する。
 */
void OnTimer() {
    gObservationEvents.onTimer();
}

/**
 * 版表示の削除通知を転送する。
 */
void OnChartEvent(const int fromId, const long &fromLong, const double &fromDouble, const string &fromName) {
    gVersionLabel.onChartEvent(fromId, fromName);
}
