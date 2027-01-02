//+------------------------------------------------------------------+
//|                                     ZigZagElliotAlertHistory.mq5 |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property indicator_chart_window
#property indicator_buffers 1
#property indicator_plots   1
#property indicator_type1   DRAW_NONE

#include <Mstng\Database\DatabaseDestination.mqh>
#include <Mstng\Database\DatabaseYear.mqh>
#include <Mstng\Database\ZigZagElliotDatabaseDefaults.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotVersion.mqh>
#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotVersionLabel.mqh>
#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryConfig.mqh>
#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryController.mqh>
#include <Mstng\Util\Util.mqh>

#property version   ZIGZAG_ELLIOT_ALERT_HISTORY_VERSION

input group "01. Alert DB"

/** 標準DBは通常チャートで年別参照、検証専用は固定パスで参照する。 */
input(name="アラートDB参照先") TesterDatabaseTarget alertDatabaseTarget = TESTER_DB_STANDARD;

/** 旧チャートの独自DB指定を履歴参照でのみ引き継ぐ。 */
input(name="旧DBの相対パス（標準選択時のみ・空欄は自動）") string alertDatabaseFileName = "";

/** CommonフォルダのDBを利用する場合true。 */
input(name="Commonフォルダを使用") bool alertDatabaseUseCommonFolder = true;

/** 通常版Alertと共通の年別設定。 */
const bool alertYearly = ZZE_DATABASE_YEARLY;
const int alertFirstYear = ZZE_DATABASE_FIRST_YEAR;

input group "02. アラート選択"

/** 0は条件に一致する最新Run一つを選ぶ。 */
input(name="Run ID（0=条件に一致する最新Run）") long alertRunId = 0;
/** 開始日。時刻部分は使用しない。 */
input(name="表示開始日（サーバー日付、0=制限なし）") datetime alertStartDate = 0;
/** 終了日。当日を含み、時刻部分は使用しない。 */
input(name="表示終了日（当日を含む、0=制限なし）") datetime alertEndDate = 0;
/** 初期表示と最新Runの選択をENTRY成立だけにする場合true。チャートで解除可能。 */
input(name="ENTRY成立のみ表示") bool alertEntryOnly = false;

input group "03. チャート表示"

/** 現在足に加えて表示する上位足数。 */
input(name="波動ラベルの上位足数") ZigZagElliotAlertHistoryHigherCount alertHigherCount = ALERT_HISTORY_HIGHER_THREE;
/** 判定時価格・SL候補・FE価格線の表示。 */
input(name="判定時価格・SL候補・FEを表示") bool alertShowPrices = true;
/** 各時間足の保存情報表の表示。 */
input(name="時間足の情報表を表示") bool alertShowTable = true;

/** EMA200曲線と保存値の表示。 */
input(name="EMA200線を表示") bool alertShowEma200 = true;
/** EMA200曲線と保存値に使用する時間足。 */
input(name="EMA200表示時間足") ZigZagElliotAlertHistoryEmaTimeFrame alertEma200TimeFrame = ALERT_HISTORY_EMA_H1;

/** 履歴表示の制御。 */
ZigZagElliotAlertHistoryController *gHistoryController = NULL;

/** このチャートの稼働版表示。 */
ZigZagElliotVersionLabel gVersionLabel;

/**
 * 履歴表示専用インジケーターを初期化する。
 */
int OnInit() {
    ZigZagElliotAlertHistoryConfig config;
    bool legacy = alertDatabaseTarget == TESTER_DB_STANDARD
        && alertDatabaseFileName != "" && alertDatabaseFileName != ZZE_DATABASE_ALERT;
    config.databaseFileName = DatabaseDestination::resolve(ZZE_DATABASE_ALERT, alertDatabaseTarget, true);
    if (legacy) {
        config.databaseFileName = alertDatabaseFileName;
    }

    config.useCommonFolder = alertDatabaseUseCommonFolder;
    bool useYears = alertYearly && !Util::isStrategyTester()
        && alertDatabaseTarget == TESTER_DB_STANDARD && !legacy;
    if (!DatabaseYear::configure(useYears, alertFirstYear, config.firstYear)) {
        return INIT_PARAMETERS_INCORRECT;
    }

    config.runId = alertRunId;
    config.startDate = alertStartDate;
    config.endDate = alertEndDate;
    config.entryOnly = alertEntryOnly;
    config.higherCount = (int)alertHigherCount;
    config.showPrices = alertShowPrices;
    config.showTable = alertShowTable;
    config.showEma200 = alertShowEma200;
    config.ema200TimeFrame = (ENUM_TIMEFRAMES)alertEma200TimeFrame;
    gHistoryController = new ZigZagElliotAlertHistoryController();
    if (gHistoryController == NULL) {
        return INIT_FAILED;
    }
    int result = gHistoryController.initialize(config);
    if (result != INIT_SUCCEEDED) {
        delete gHistoryController;
        gHistoryController = NULL;
    } else {
        gVersionLabel.show("ZigZagElliotAlertHistory", ZIGZAG_ELLIOT_ALERT_HISTORY_VERSION);
    }

    return result;
}

/**
 * 自分が作成した表示とDB接続を解放する。
 */
void OnDeinit(const int fromReason) {
    gVersionLabel.destroy();
    if (gHistoryController != NULL) {
        delete gHistoryController;
        gHistoryController = NULL;
    }
}

/**
 * 価格系列の更新では保存済み分析を変更しない。
 */
int OnCalculate(const int ratesTotal, const int previousCalculated,
        const datetime &time[], const double &open[], const double &high[],
        const double &low[], const double &close[], const long &tickVolume[],
        const long &volume[], const int &spread[]) {
    if (gHistoryController != NULL) {
        gHistoryController.onCalculate(previousCalculated == 0);
    }

    return ratesTotal;
}

/**
 * 非同期履歴取得とチャート再配置を処理する。
 */
void OnTimer() {
    if (gHistoryController != NULL) {
        gHistoryController.onTimer();
    }
}

/**
 * 履歴選択と表示切り替えの操作を転送する。
 */
void OnChartEvent(const int fromId, const long &fromLongParameter,
        const double &fromDoubleParameter, const string &fromStringParameter) {
    gVersionLabel.onChartEvent(fromId, fromStringParameter);
    if (gHistoryController != NULL) {
        gHistoryController.onChartEvent(fromId, fromStringParameter, fromLongParameter, fromDoubleParameter);
    }
}
