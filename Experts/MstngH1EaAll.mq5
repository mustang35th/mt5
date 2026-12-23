//+------------------------------------------------------------------+
//|                                                 MstngH1EaAll.mq5 |
//|                                            Copyright 2026, Mstng |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

/**
 * Package: Experts
 * File: MstngH1EaAll.mq5
 *
 * M5観測と同じ28通貨をH1で管理するEAの入口。
 * テスターでは口座推移・標準統計・対象約定をDBに記録し、任意で既存の基準CSVも出力する。
 */
#property copyright "Copyright 2026, Mstng"
#property version "1.11"
#property strict
#property description "28通貨H1の新規Entry・ポジション・SL管理"

#include <Mstng\Util\Util.mqh>
#include <MstngH1Ea\Analysis\H1EaBaselineReport.mqh>
#include <MstngH1Ea\Analysis\H1EaResultRecorder.mqh>
#include <MstngH1Ea\H1EaMultiSymbolController.mqh>
#include <MstngH1Ea\Presentation\H1EaFloatingProfitMonitor.mqh>
#include <MstngH1Ea\Presentation\H1EaStatusPanel.mqh>

input group "共通設定（28通貨のH1エントリー・保護管理）"
input double InpLotSize = 0.01; // 固定ロット
input double InpMaxInitialStopLossPips = 100.0; // 最大初期SL幅(pips)・正の値必須

input group "テスター設定"
input datetime InpTesterTradeStartTime = D'2026.01.01 00:00'; // 売買開始日時(サーバー時刻)・0=制限なし・LIVEでは無効
input bool InpExportBaselineReport = false; // 基準テスト集計用CSVを出力（テスターのみ）

input group "表示設定"
input bool InpShowStatusPanel = true; // 28通貨の状態パネルを表示

/** 読取専用の状態パネル。 */
H1EaStatusPanel statusPanel;

/** 全通貨と通貨別の表示専用評価損益。 */
H1EaFloatingProfitMonitor floatingProfitMonitor;

/** テスター専用の読取・集計用CSV出力。 */
H1EaBaselineReport baselineReport;

/** CSV設定と独立したテスター結果のDB記録。 */
H1EaResultRecorder resultRecorder;

/** 固定28通貨の全体管理。 */
H1EaMultiSymbolController *controller = NULL;

/**
 * 全通貨を登録し、親のTimerを開始する。起動中に取引を開始しない。
 */
int OnInit() {
    if (controller != NULL) {
        return INIT_FAILED;
    }
    if (Util::isStrategyTester()) {
        // 分析用インジケーターの自動表示を抑止する。
        TesterHideIndicators(true);
    }
    controller = new H1EaMultiSymbolController();
    if (controller == NULL) {
        return INIT_FAILED;
    }
    if (!controller.initialize(InpLotSize, InpMaxInitialStopLossPips, InpTesterTradeStartTime)
            || !controller.startTimer()) {
        controller.shutdown(REASON_INITFAILED);
        delete controller;
        controller = NULL;
        return INIT_FAILED;
    }
    initializeFloatingProfitMonitor();
    statusPanel.initialize(ChartID(), InpShowStatusPanel);
    updateStatusPanel();
    initializeBaselineReport();
    initializeResultRecorder();
    return INIT_SUCCEEDED;
}

/**
 * Timerと全通貨の分析リソースを解放する。
 */
void OnDeinit(const int fromReason) {
    baselineReport.close();
    statusPanel.clear();
    if (controller != NULL) {
        controller.shutdown(fromReason);
        delete controller;
        controller = NULL;
    }
    // 子Runと約定監査の終了保存が済んでから記録状態を確定する。
    resultRecorder.close(fromReason);
}

/**
 * 通貨を1つずつ巡回する。チャート通貨のTick到着には依存しない。
 */
void OnTimer() {
    if (controller != NULL) {
        controller.onTimer();
        baselineReport.sample();
        resultRecorder.sample();
        updateStatusPanel();
    }
}

/**
 * 設置チャート通貨の保護をTickで補助する。
 */
void OnTick() {
    if (controller != NULL) {
        controller.onTick();
        baselineReport.sample();
        resultRecorder.sample();
        updateStatusPanel();
    }
}

/**
 * 対象通貨へ通知を振り分け、重い照合は後続イベントへ委ねる。
 */
void OnTradeTransaction(const MqlTradeTransaction &fromTransaction,
        const MqlTradeRequest &fromRequest, const MqlTradeResult &fromResult) {
    if (controller != NULL) {
        controller.onTradeTransaction(fromTransaction, fromRequest, fromResult);
        resultRecorder.sample(true);
    }
}

/**
 * 状態コピーを表示へ渡す。判定・保護完了後だけ呼び、非表示時の集計を省略する。
 */
void updateStatusPanel() {
    if (controller == NULL || !statusPanel.isRefreshDue()) {
        return;
    }
    H1EaMonitorState state;
    controller.getMonitorState(state);
    floatingProfitMonitor.updateAndCopy(state);
    statusPanel.draw(state);
}

/**
 * サイズ変更と状態一覧のページ切り替えを描画クラスへ渡す。
 */
void OnChartEvent(const int fromId, const long &fromLongParam, const double &fromDoubleParam,
        const string &fromStringParam) {
    statusPanel.onChartEvent(fromId, fromStringParam);
    updateStatusPanel();
}

/**
 * 登録済みの通貨・Magicを表示専用集計へ渡す。DBやCSVは読み直さない。
 */
void initializeFloatingProfitMonitor() {
    if (controller == NULL) {
        return;
    }
    H1EaRunEntity runs[28];
    for (int i = 0; i < 28; i++) {
        H1EaRestorationState state;
        if (!controller.getRestorationState(i, state)) {
            return;
        }
        runs[i] = state.run;
    }
    floatingProfitMonitor.initialize(runs);
}

/**
 * 共通DBに保存した28 Runの識別情報を、テスター専用の観測クラスへ渡す。
 */
void initializeBaselineReport() {
    if (!Util::isStrategyTester() || !InpExportBaselineReport || controller == NULL) {
        return;
    }
    H1EaRunEntity runs[28];
    for (int i = 0; i < 28; i++) {
        H1EaRestorationState state;
        if (!controller.getRestorationState(i, state)) {
            return;
        }
        runs[i] = state.run;
    }
    baselineReport.initialize(runs, InpTesterTradeStartTime);
}

/**
 * テスト終了時の成績と約定履歴を保存する。最適化は既存仕様どおり非対応。
 */
double OnTester() {
    baselineReport.finish();
    resultRecorder.finish();
    return 0.0;
}

/**
 * CSV出力を無効にした場合も28 Runの結果をDBへ記録する。
 */
void initializeResultRecorder() {
    if (!Util::isStrategyTester() || controller == NULL) {
        return;
    }
    H1EaRunEntity runs[28];
    for (int i = 0; i < 28; i++) {
        H1EaRestorationState state;
        if (!controller.getRestorationState(i, state)) {
            Logger logger;
            logger.setSymbolNameAndTimeFrame(_Symbol, PERIOD_H1);
            logger.error(__FUNCTION__, "RESULT_RUN_STATE_UNAVAILABLE");
            return;
        }
        runs[i] = state.run;
    }
    resultRecorder.initialize(runs, InpTesterTradeStartTime);
}
