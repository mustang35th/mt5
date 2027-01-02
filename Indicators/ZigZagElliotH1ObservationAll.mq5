//+------------------------------------------------------------------+
//|                                 ZigZagElliotH1ObservationAll.mq5 |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property indicator_chart_window
#property indicator_buffers 1
#property indicator_plots   1
#property indicator_label1  "H1ObservationAllHidden"
#property indicator_type1   DRAW_NONE

#include <Mstng\Database\DatabaseDestination.mqh>
#include <Mstng\Database\ZigZagElliotDatabaseDefaults.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotVersion.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotVersionLabel.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\ElliotObservationDefaults.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\ElliotObservationEvents.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\ElliotObservationInitializer.mqh>
#include <Mstng\Util\Util.mqh>

#property version   ZIGZAG_ELLIOT_H1_OBSERVATION_VERSION

/** LIVEでは常に標準DBを使用する。 */
input(name="テスターDB保存先") TesterDatabaseTarget testerDatabaseTarget = TESTER_DB_VERIFICATION;

/** 観測データベースで共通フォルダを使用する場合true。 */
input bool observationDatabaseUseCommonFolder = true;

/** Alert DBと同じ開始年にする。 */
const bool observationYearly = ZZE_DATABASE_YEARLY;
const int observationFirstYear = ZZE_DATABASE_FIRST_YEAR;

/** 28通貨のH1境界を確認する間隔秒。 */
input int observationTimerSeconds = ZZE_OBSERVATION_TIMER_SECONDS;

/** DB接続または保存失敗後の再試行間隔秒。 */
input int observationDatabaseRetrySeconds = ZZE_OBSERVATION_DB_RETRY_SECONDS;

/** TESTERで観測保存を開始するサーバー時刻。0の場合は従来どおり。 */
input datetime observationTesterSaveStartTime = 0;

/** 保存待ちSnapshot FIFOの最大件数。 */
input int observationQueueCapacity = ZZE_OBSERVATION_QUEUE_CAPACITY;

/** 実行状態パネルを表示する場合true。 */
input bool statusPanelVisible = ZZE_OBSERVATION_PANEL_VISIBLE;

/** 実行状態パネルへ28通貨の詳細を表示する場合true。 */
input bool statusPanelDetailVisible = ZZE_OBSERVATION_DETAIL_VISIBLE;

/** 実行状態パネルの配置基準角。 */
input ENUM_BASE_CORNER statusPanelCorner = ZZE_OBSERVATION_PANEL_CORNER;

/** 実行状態パネルのX方向距離。 */
input int statusPanelXDistance = ZZE_OBSERVATION_PANEL_X;

/** 実行状態パネルのY方向距離。 */
input int statusPanelYDistance = ZZE_OBSERVATION_PANEL_Y;

/** 描画専用インジケーターの非表示バッファ。 */
double gHiddenBuffer[];

/** 全通貨観測イベントとパネルの管理。 */
ElliotObservationEvents gObservationEvents;

/** このチャートの稼働版表示。 */
ZigZagElliotVersionLabel gVersionLabel;

/**
 * インジケーターを初期化する。
 *
 * @return 初期化結果
 */
int OnInit() {
    bool tester = Util::isStrategyTester();
    string observationDatabaseFileName = DatabaseDestination::resolve(
        ZZE_DATABASE_ALERT, testerDatabaseTarget, tester);
    DatabaseDestination::prepareWriter(testerDatabaseTarget, tester, observationDatabaseUseCommonFolder);

    ElliotObservationDatabaseSettings database = {
        observationDatabaseFileName, observationDatabaseUseCommonFolder, observationYearly, observationFirstYear
    };
    ElliotObservationSchedule schedule = {
        observationTimerSeconds, observationDatabaseRetrySeconds, observationTesterSaveStartTime, observationQueueCapacity
    };
    ElliotObservationPanelSettings panel = {
        statusPanelVisible, statusPanelCorner, statusPanelXDistance, statusPanelYDistance, statusPanelDetailVisible
    };

    int result = ElliotObservationInitializer::initialize(
        gHiddenBuffer, gObservationEvents, database, schedule, panel, false, "");
    if (result == INIT_SUCCEEDED) {
        gVersionLabel.show("ZigZagElliotH1ObservationAll", ZIGZAG_ELLIOT_H1_OBSERVATION_VERSION);
    }

    return result;
}

/**
 * インジケーター終了時に表示と収集リソースを解放する。
 *
 * @param fromReason 終了理由
 */
void OnDeinit(const int fromReason) {
    gVersionLabel.destroy();
    gObservationEvents.destroy();
}

/**
 * TESTERの価格更新をコントローラーへ通知する。
 *
 * @param fromRatesTotal 全バー数
 * @param fromPrevCalculated 前回計算済みバー数
 * @param fromTime 時刻配列
 * @param fromOpen 始値配列
 * @param fromHigh 高値配列
 * @param fromLow 安値配列
 * @param fromClose 終値配列
 * @param fromTickVolume ティック出来高配列
 * @param fromVolume 出来高配列
 * @param fromSpread スプレッド配列
 * @return 次回計算用の処理済みバー数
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
 * H1境界確認と保存処理をコントローラーへ通知する。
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
