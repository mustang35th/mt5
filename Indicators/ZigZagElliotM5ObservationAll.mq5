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

#include <Mstng\Common\IndicatorMemoryTiming.mqh>
#include <Mstng\Database\DatabaseYear.mqh>
#include <Mstng\Database\ZigZagElliotDatabaseDefaults.mqh>
#include <Mstng\Draw\Observation\DrawH1ElliotObservationAllStatus.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotVersion.mqh>
#include <Mstng\Indicator\ZigZagElliot\Correction\M5ObservationCorrectionSettings.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\M5ElliotObservationAllController.mqh>
#include <Mstng\Util\Util.mqh>

#property version   ZIGZAG_ELLIOT_M5_OBSERVATION_VERSION

input group "01 保存先（M5専用DB）"
/** 観測データベースファイル名。H1・AlertのDBは指定しない。 */
input string observationDatabaseFileName = ZZE_DATABASE_M5_OBSERVATION;
/** 共通フォルダーへ保存する場合true。 */
input bool observationDatabaseUseCommonFolder = true;
/** LIVEの通常観測と補正の保存先を年別に切り替える。 */
input(name="M5観測DBの年別自動切替（LIVE）") bool m5ObservationYearly = ZZE_DATABASE_YEARLY;
/** サーバー暦年での切替開始年。 */
input(name="M5観測DBの年別開始年") int m5ObservationFirstYear = ZZE_DATABASE_FIRST_YEAR;

input group "02 収集・再試行"
/** LIVEで28通貨のM5境界を確認する間隔秒。 */
input int observationTimerSeconds = 2;
/** DB接続または保存失敗後の再試行間隔秒。 */
input int observationDatabaseRetrySeconds = 15;
/** 保存待ちSnapshot数。672件は28通貨で約2時間分。 */
input int observationQueueCapacity = 672;

input group "03 TESTER"
/** 保存開始サーバー時刻。0は各通貨の初回成功から。JSTではない。 */
input datetime observationTesterSaveStartTime = 0;
input group "04 補正保存先（常時収集）"
/** LIVE補正DB。観測DB・TESTER補正DBとは分け、Common設定を共用する。 */
input(name="LIVE補正DBファイル名") string observationCorrectionLiveDatabaseFileName = ZZE_DATABASE_CORRECTION_LIVE;
/** TESTER補正DB。既存SETの保存先指定を維持する。 */
input(name="TESTER補正DBファイル名") string observationCorrectionDatabaseFileName = ZZE_DATABASE_CORRECTION_TEST;

input group "05 状態表示"
/** 実行状態パネルを表示する場合true。 */
input bool statusPanelVisible = true;
/** 28通貨の状態・直近取得品質を表示する場合true。 */
input bool statusPanelDetailVisible = true;
/** パネル配置基準角。 */
input ENUM_BASE_CORNER statusPanelCorner = CORNER_LEFT_UPPER;
/** パネルX方向距離。 */
input int statusPanelXDistance = 12;
/** パネルY方向距離。 */
input int statusPanelYDistance = 12;

/** 非表示バッファ。 */
double gHiddenBuffer[];
/** 全28通貨M5観測コントローラー。 */
M5ElliotObservationAllController *gObservationController = NULL;
/** H1と共通の状態パネル。M5では品質表示を有効にする。 */
DrawH1ElliotObservationAllStatus *gObservationStatusView = NULL;

/** 最後にタイマーを受信した単調時刻（ミリ秒）。 */
ulong gLastObservationTimer = 0;

/** 遅延中の代替巡回時刻。通常タイマーで解除する。 */
ulong gLastObservationFallback = 0;
/** 状態表示失敗を出力済みの場合true。 */
bool gStatusDrawErrorLogged = false;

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

    string correctionDatabase;
    if (!M5ObservationCorrectionSettings::selectDatabase(observationDatabaseFileName,
            observationCorrectionLiveDatabaseFileName, observationCorrectionDatabaseFileName,
            Util::isStrategyTester(), correctionDatabase)) {
        Print("[ERROR] M5 correction requires separate observation, LIVE and TESTER database paths.");
        return INIT_PARAMETERS_INCORRECT;
    }

    if (!SetIndexBuffer(0, gHiddenBuffer, INDICATOR_DATA)) {
        return INIT_FAILED;
    }

    gObservationController = new M5ElliotObservationAllController();
    if (gObservationController == NULL) {
        return INIT_FAILED;
    }

    int firstYear = 0;
    if (!DatabaseYear::configure(m5ObservationYearly && !Util::isStrategyTester(),
            m5ObservationFirstYear, firstYear)) {
        Print("[ERROR] M5 Observation All invalid start year.");
        delete gObservationController;
        gObservationController = NULL;

        return INIT_PARAMETERS_INCORRECT;
    }

    int initializeResult = gObservationController.initialize(
        observationDatabaseFileName,
        observationDatabaseUseCommonFolder,
        observationTimerSeconds,
        observationDatabaseRetrySeconds,
        observationTesterSaveStartTime,
        observationQueueCapacity,
        true,
        correctionDatabase,
        firstYear
    );
    if (initializeResult != INIT_SUCCEEDED) {
        Print("[ERROR] M5 Observation All initialization failed. ",
            gObservationController.getStatus().message);
        delete gObservationController;
        gObservationController = NULL;
        return initializeResult;
    }

    gObservationStatusView = new DrawH1ElliotObservationAllStatus(
        ChartID(),
        StringFormat("%I64d", ChartID()),
        statusPanelCorner,
        statusPanelXDistance,
        statusPanelYDistance,
        statusPanelDetailVisible,
        true
    );
    if (gObservationStatusView == NULL) {
        delete gObservationController;
        gObservationController = NULL;
        return INIT_FAILED;
    }

    gLastObservationTimer = GetTickCount64();
    gLastObservationFallback = 0;
    gObservationStatusView.setVisible(statusPanelVisible);
    updateStatusPanel();
    IndicatorSetString(INDICATOR_SHORTNAME, "ZigZag Elliott M5 Observation ALL");

    return INIT_SUCCEEDED;
}

/**
 * 表示と収集リソースを解放する。
 *
 * @param fromReason 終了理由。
 */
void OnDeinit(const int fromReason) {
    if (gObservationStatusView != NULL) {
        delete gObservationStatusView;
        gObservationStatusView = NULL;
    }
    if (gObservationController != NULL) {
        delete gObservationController;
        gObservationController = NULL;
    }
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
    if (gObservationController == NULL) {
        return fromRatesTotal;
    }
    int calculated = gObservationController.onCalculate(fromRatesTotal);
    if (Util::isStrategyTester()) {
        updateStatusPanel();
    } else if (shouldRunObservationFallback(GetTickCount64())) {
        gObservationController.onTimer();
        updateStatusPanel();
    }
    return calculated;
}

/**
 * LIVEのM5境界確認・解析・保存を実行する。
 */
void OnTimer() {
    ulong eventStarted = GetMicrosecondCount();
    if (gObservationController == NULL) {
        return;
    }
    gLastObservationTimer = GetTickCount64();
    gLastObservationFallback = 0;
    gObservationController.onTimer();
    updateStatusPanel();
    IndicatorMemoryTiming::recordTimer(eventStarted);
}

/**
 * 収集状態と直近取得品質を状態パネルへ反映する。
 */
void updateStatusPanel() {
    if (gObservationController == NULL || gObservationStatusView == NULL) {
        return;
    }
    ulong displayStart = GetMicrosecondCount();
    H1ElliotObservationAllStatus *status = gObservationController.getStatus();
    bool success = status == NULL || gObservationStatusView.draw(status);
    gObservationController.finishM5Cycle(displayStart);
    if (success) {
        return;
    }
    if (!gStatusDrawErrorLogged) {
        Print("[ERROR] M5 Observation All status panel draw failed.");
        gStatusDrawErrorLogged = true;
    }
}

/**
 * タイマーが3周期届かない場合だけ、気配更新から最大1周期に1回巡回する。
 * 既存の基準足判定と保存待ち管理をそのまま使用する。
 */
bool shouldRunObservationFallback(const ulong fromNow) {
    ulong interval = (ulong)observationTimerSeconds * 1000;
    if (interval == 0 || fromNow - gLastObservationTimer < interval * 3
            || (gLastObservationFallback != 0 && fromNow - gLastObservationFallback < interval)) {
        return false;
    }

    if (gLastObservationFallback == 0) {
        PrintFormat("[INFO] M5_OBS_TIMER_GAP elapsedMs=%I64u fallback=OnCalculate",
            fromNow - gLastObservationTimer);
    }

    gLastObservationFallback = fromNow;

    return true;
}
