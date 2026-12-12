//+------------------------------------------------------------------+
//|                               ZigZagElliotCorrectionHistory.mq5   |
//+------------------------------------------------------------------+
#property version "1.01"
#property description "M5の売買判定・観測専用の補正履歴を保存時の波動パネルで閲覧します。"
#property indicator_chart_window
#property indicator_buffers 1
#property indicator_plots 1
#property indicator_type1 DRAW_NONE

#include <Mstng\Indicator\ZigZagElliotCorrectionHistory\ZigZagElliotCorrectionHistoryController.mqh>

input group "01. 補正検証DB"
/** 通常版または全通貨観測で作成した補正DB。 */
input(name="補正検証DBファイル名") string correctionDatabaseFileName = "mstng-zigzag-elliot-correction-test.sqlite";
/** 収集時と同じCommon設定。 */
input(name="Commonフォルダを使用") bool correctionDatabaseCommon = true;
/** 0は条件に合う最新Run。 */
input(name="Run ID（0=条件に一致する最新Run）") long correctionRunId = 0;

input group "02. 表示対象"
/** Run IDが0の場合も収集種別で絞り込んでから最新Runを選択する。 */
input(name="収集種別") ZigZagElliotCorrectionSource correctionSource = ELLIOT_CORRECTION_SOURCE_ALL;
/** サーバー日時。0は開始制限なし。 */
input(name="開始日時（サーバー時刻、0=制限なし）") datetime correctionStartTime = 0;
/** 指定時刻を含まない。0は終了制限なし。 */
input(name="終了日時（この時刻を含まない、0=制限なし）") datetime correctionEndTime = 0;
/** falseでは補正なし・対象外・失敗も状態のみ表示する。 */
input(name="補正成功のみ表示") bool correctionAppliedOnly = true;

/** 閲覧処理の所有者。 */
ZigZagElliotCorrectionHistoryController *gCorrectionHistory = NULL;

/**
 * 閲覧用接続とパネルを準備する。
 */
int OnInit() {
    gCorrectionHistory = new ZigZagElliotCorrectionHistoryController();
    if (gCorrectionHistory == NULL || !gCorrectionHistory.initialize(correctionDatabaseFileName,
            correctionDatabaseCommon, correctionRunId, correctionStartTime, correctionEndTime,
            correctionAppliedOnly, correctionSource)) {
        return INIT_FAILED;
    }
    if (!EventSetTimer(1)) {
        return INIT_FAILED;
    }

    return INIT_SUCCEEDED;
}

/**
 * 自分のタイマー・パネル・マーカーだけを解放する。
 */
void OnDeinit(const int fromReason) {
    EventKillTimer();
    if (gCorrectionHistory != NULL) {
        delete gCorrectionHistory;
        gCorrectionHistory = NULL;
    }
}

/**
 * 価格更新では保存波動を再分析しない。
 */
int OnCalculate(const int ratesTotal, const int previousCalculated,
        const datetime &time[], const double &open[], const double &high[], const double &low[],
        const double &close[], const long &tickVolume[], const long &volume[], const int &spread[]) {
    return ratesTotal;
}

/**
 * 表示範囲更新と非同期価格履歴の取得を進める。
 */
void OnTimer() {
    if (gCorrectionHistory != NULL) {
        gCorrectionHistory.onTimer();
    }
}

/**
 * マーカー・共通パネルの操作を転送する。
 */
void OnChartEvent(const int fromId, const long &fromLong, const double &fromDouble, const string &fromName) {
    if (gCorrectionHistory != NULL) {
        gCorrectionHistory.onChartEvent(fromId, fromName);
    }
}
