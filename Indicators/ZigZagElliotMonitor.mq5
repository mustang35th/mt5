//+------------------------------------------------------------------+
//|                                          ZigZagElliotMonitor.mq5 |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

// 複数通貨ペアのM1・M5エントリーを監視・通知し、同じ監視足の全件完了後に優先候補を1ペア自動表示する。
// 通常版と同じくH1・H4 EMA200一致をシグナル条件とし、初回成立後にH1親波値幅でENTRYを判定する。
// 通常版と同じく、元のH4・H1 EMA200が監視足の方向と一致するときだけD1～M15の最大2足を補正する。
// 表示優先度はH1親波P50未満、P50以上、比較不能の順。同区分はspread/P50、同点は直前表示を優先する。
#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link "https://www.mql5.com"
#property indicator_chart_window
#property indicator_buffers 1
#property indicator_plots 1
#property indicator_type1 DRAW_NONE
#property indicator_label1 "MonitorHidden"

#include <Mstng\Common\IndicatorMemoryTiming.mqh>
#include <Mstng\Database\CurrencyStrengthDatabaseDefaults.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotVersion.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\ZigZagElliotTimeFramePolicy.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotVersionLabel.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\ElliotStrengthDatabaseSettings.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Scan\ZigZagElliotMonitorTarget.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorConfig.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorController.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorFrame.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorNotification.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\Util.mqh>

#property version   ZIGZAG_ELLIOT_MONITOR_VERSION

input group "01. 通貨ペア・M1・M5監視"
input(name="起動時の監視対象") ENUM_ZIGZAG_MONITOR_TARGET monitorTargetMode = ZIGZAG_MONITOR_TARGET_GMO;
input(name="監視を開始") bool monitoringEnabled = true;
input(name="ENTRY通知") ENUM_ZIGZAG_MONITOR_NOTIFY entryNotificationMode = ZIGZAG_MONITOR_NOTIFY_POPUP;
input(name="全通貨確認後に優先候補を自動表示") bool autoOpenEnabled = true;
input(name="チャート表示の最大枚数（手動・自動）") int maxOpenCharts = 18;
input(name="新規チャートのテンプレート（空欄=適用なし）")
string chartTemplateName = "\\Profiles\\Templates\\ZigZagElliot-4.tpl";
input(name="自動表示時にチャートを前面へ") bool bringToFront = true;
input(name="一覧の文字サイズ") int monitorFontSize = 10;

input group "02. 通貨強弱DB・集計"
input(name="参照元（LIVE／TESTER）")
CurrencyStrengthRankDatabaseProfile currencyStrengthDatabaseProfile =
    CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_LIVE_THEN_TESTER;
input(name="投票方式") CurrencyStrengthVoteWeightMode currencyStrengthVoteWeightMode =
    CURRENCY_STRENGTH_VOTE_WEIGHT_WEIGHTED;
input(name="通貨強弱DBファイル名") string currencyStrengthDatabaseFileName = CURRENCY_STRENGTH_DATABASE_FILE;
const bool currencyStrengthDatabaseSplitByYear = CURRENCY_STRENGTH_DATABASE_SPLIT_BY_YEAR;
input(name="通貨強弱DBにCommonフォルダを使用") bool currencyStrengthDatabaseUseCommonFolder = true;

input group "03. パネル表示"
input(name="端末表示名") string terminalDisplayName = "";

input group "04. 判定検証"

/** M1・M5の判定比較に使う詳細ログ。 */
input(name="判定比較ログを出力") bool decisionLogEnabled = false;

/** 非表示バッファ。 */
double monitorHiddenBuffer[];

/** 監視処理の所有先。 */
ZigZagElliotMonitorController *monitorController = NULL;

/** このチャートの稼働版表示。 */
ZigZagElliotVersionLabel gVersionLabel;

/**
 * 通常チャートで選択した通貨ペアのM1・M5監視を初期化する。
 */
int OnInit() {
    Logger logger(LOG_INFO);
    if (Util::isStrategyTester()) {
        logger.error(__FUNCTION__, "ZigZagElliotMonitor is available on normal charts only.");

        return INIT_PARAMETERS_INCORRECT;
    }

    if (!ZigZagElliotMonitorTarget::isValid(monitorTargetMode)
            || maxOpenCharts < 1 || maxOpenCharts > 28 || monitorFontSize < 8 || monitorFontSize > 16
            || currencyStrengthDatabaseFileName == "") {
        logger.error(__FUNCTION__, "Invalid monitor display or database settings.");

        return INIT_PARAMETERS_INCORRECT;
    }

    if (!SetIndexBuffer(0, monitorHiddenBuffer, INDICATOR_DATA)) {
        return INIT_FAILED;
    }

    IndicatorSetString(INDICATOR_SHORTNAME, "ZigZagElliotMonitor");
    if (!MonitorFrame::supported(_Period)) {
        logger.info(__FUNCTION__, "監視停止。M1またはM5を選択してください。");
        gVersionLabel.show("ZigZagElliotMonitor", ZIGZAG_ELLIOT_MONITOR_VERSION + "  監視停止（M1・M5専用）");

        return INIT_SUCCEEDED;
    }

    ZigZagElliotMonitorConfig config;
    config.entryConfig.decisionLogEnabled = decisionLogEnabled;
    config.entryConfig.higherAddedPointLimit = indicatorHigherAddedPointLimit;
    config.targetMode = monitorTargetMode;
    config.monitoringEnabled = monitoringEnabled;
    config.entryNotificationMode = entryNotificationMode;
    config.autoOpenEnabled = autoOpenEnabled;
    config.maxOpenCharts = maxOpenCharts;
    config.templateName = chartTemplateName;
    config.bringToFront = bringToFront;
    config.fontSize = monitorFontSize;
    config.terminalDisplayName = terminalDisplayName;
    ElliotStrengthDatabaseSettings::apply(config.entryConfig, currencyStrengthDatabaseFileName,
        currencyStrengthDatabaseSplitByYear, currencyStrengthDatabaseUseCommonFolder,
        currencyStrengthDatabaseProfile, currencyStrengthVoteWeightMode);
    monitorController = new ZigZagElliotMonitorController();
    if (monitorController == NULL || !monitorController.initialize(ChartID(), config)) {
        if (monitorController != NULL) {
            delete monitorController;
            monitorController = NULL;
        }

        return INIT_FAILED;
    }

    if (!monitorController.startTimer()) {
        delete monitorController;
        monitorController = NULL;

        return INIT_FAILED;
    }

    gVersionLabel.show("ZigZagElliotMonitor", ZIGZAG_ELLIOT_MONITOR_VERSION);

    return INIT_SUCCEEDED;
}

/**
 * 画面変更の描画を集約し、時間制限付きの監視巡回は1秒周期で行う。
 */
void OnTimer() {
    ulong eventStarted = GetMicrosecondCount();
    if (monitorController != NULL) {
        monitorController.onTimer();
        IndicatorMemoryTiming::recordTimer(eventStarted);
    }
}

/**
 * コンボボックス・ボタン操作とチャート変更を担当クラスへ渡す。
 */
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam) {
    gVersionLabel.onChartEvent(id, sparam);
    if (monitorController != NULL) {
        monitorController.handleChartEvent(id, sparam, lparam, dparam);
    }
}

/**
 * 描画バッファは使用せず、分析の多重起動を避けてタイマーに集約する。
 */
int OnCalculate(const int ratesTotal, const int prevCalculated, const datetime &time[],
        const double &open[], const double &high[], const double &low[], const double &close[],
        const long &tickVolume[], const long &volume[], const int &spread[]) {
    return ratesTotal;
}

/**
 * タイマーと監視資源を解放する。開いた確認用チャートは残す。
 */
void OnDeinit(const int reason) {
    gVersionLabel.destroy();
    EventKillTimer();
    if (monitorController != NULL) {
        delete monitorController;
        monitorController = NULL;
        ChartRedraw(ChartID());
    }
}
