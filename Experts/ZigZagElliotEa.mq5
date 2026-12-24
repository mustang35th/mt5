//+------------------------------------------------------------------+
//|                                               ZigZagElliotEa.mq5 |
//|                                            Copyright 2026, Mstng |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, Mstng"
#property version "1.00"
#property strict
#property description "ZigZagElliot M5・M15・H1自動選択 / チャート通貨・全28通貨"

#include <Mstng\ExpertAdvisor\ZigZagElliotEa\ZigZagElliotEaRuntime.mqh>

input group "運用範囲（時間足はチャートに連動）"
input(name="対象通貨") ZigZagElliotEaScope inpScope = ZIGZAG_ELLIOT_CHART_SYMBOL;
input(name="稼働状態をチャートに表示") bool inpShowStatus = true;

input group "共通取引設定"
input(name="固定ロット") double inpLotSize = 0.01;
input(name="最大初期SL幅（pips）") double inpMaxInitialStopLossPips = 100.0;

input group "M5のSL設定"
input(name="初期SLの余白（pips）") double inpInitialStopLossBufferPips = 10.0;
input(name="M5トレーリングの余白（pips）") double inpTrailStopLossBufferPips = 10.0;

input group "M5通貨強弱"
input(name="通貨強弱をエントリー条件に使用") bool inpCurrencyStrengthEnabled = true;
input(name="通貨強弱DB名") string inpCurrencyStrengthDatabaseFileName = "mstng-currency-strength.sqlite";
input(name="通貨強弱DBを年別に参照") bool inpCurrencyStrengthDatabaseSplitByYear = true;
input(name="通貨強弱DBでCommonフォルダを使用") bool inpCurrencyStrengthDatabaseUseCommonFolder = true;
input(name="通貨強弱の参照元")
CurrencyStrengthRankDatabaseProfile inpCurrencyStrengthDatabaseProfile = CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_LIVE_THEN_TESTER;
input(name="通貨強弱の集計方式")
CurrencyStrengthVoteWeightMode inpCurrencyStrengthVoteWeightMode = CURRENCY_STRENGTH_VOTE_WEIGHT_WEIGHTED;

input group "M15判定設定"
input(name="D1・H4・H1の方向補正") bool inpDirectionCorrectionEnabled = true;
input(name="H4 FE上限（%、0=無効）") double inpH4Limit = 161.8;
input(name="H1 FE上限（%、0=無効）") double inpH1Limit = 161.8;

input group "テスター設定"
input(name="売買開始日時（サーバー時刻、0=制限なし）")
datetime inpTesterTradeStartTime = D'2026.01.01 00:00';

/** 稼働中の統合EA。 */
ZigZagElliotEaRuntime *runtime = NULL;

/**
 * チャートの時間足と設定を対応するControllerへ渡す。
 */
int OnInit() {
    ZigZagElliotEaConfig config;
    config.settings.lotSize = inpLotSize;
    config.settings.maxInitialStopLossPips = inpMaxInitialStopLossPips;
    config.settings.initialStopLossBufferPips = inpInitialStopLossBufferPips;
    config.settings.trailStopLossBufferPips = inpTrailStopLossBufferPips;
    config.settings.testerTradeStartTime = inpTesterTradeStartTime;
    config.settings.currencyStrengthEnabled = inpCurrencyStrengthEnabled;
    config.settings.currencyStrengthDatabaseFileName = inpCurrencyStrengthDatabaseFileName;
    config.settings.currencyStrengthDatabaseSplitByYear = inpCurrencyStrengthDatabaseSplitByYear;
    config.settings.currencyStrengthDatabaseUseCommonFolder = inpCurrencyStrengthDatabaseUseCommonFolder;
    config.settings.currencyStrengthDatabaseProfile = inpCurrencyStrengthDatabaseProfile;
    config.settings.currencyStrengthVoteWeightMode = inpCurrencyStrengthVoteWeightMode;

    config.directionCorrectionEnabled = inpDirectionCorrectionEnabled;
    config.h4Limit = inpH4Limit;
    config.h1Limit = inpH1Limit;

    runtime = new ZigZagElliotEaRuntime();
    if (runtime == NULL || !runtime.initialize(inpScope, config, inpShowStatus)) {
        releaseRuntime(REASON_INITFAILED);
        return INIT_FAILED;
    }

    return INIT_SUCCEEDED;
}

/**
 * 起動中のチャート通貨のTickを処理する。
 */
void OnTick() {
    if (runtime != NULL) {
        runtime.onTick();
    }
}

/**
 * 選択した運用範囲のTimerを処理する。
 */
void OnTimer() {
    if (runtime != NULL) {
        runtime.onTimer();
    }
}

/**
 * 注文・約定・SL変更を管理中の戦略へ通知する。
 */
void OnTradeTransaction(const MqlTradeTransaction &fromTransaction,
        const MqlTradeRequest &fromRequest, const MqlTradeResult &fromResult) {
    if (runtime != NULL) {
        runtime.onTradeTransaction(fromTransaction, fromRequest, fromResult);
    }
}

/**
 * 時間足変更でもRunを終了し、変更先で復元する。
 */
void OnDeinit(const int fromReason) {
    releaseRuntime(fromReason);
}

/**
 * 初期化失敗後に再度終了通知が来ても二重解放しない。
 */
void releaseRuntime(const int fromReason) {
    if (runtime != NULL) {
        runtime.shutdown(fromReason);
        delete runtime;
        runtime = NULL;
    }
}
