//+------------------------------------------------------------------+
//|                                             H1EaMonitorState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_RUNTIME_MONITORSTATE_MQH
#define MSTNGH1EA_RUNTIME_MONITORSTATE_MQH

#include <MstngEaCommon\Runtime\EaMonitorState.mqh>

/**
 * 通貨別の表示専用コピー。巡回可否と取引の最終確認値を保持し、発注許可には使わない。
 */
struct H1EaMonitorSymbolState {
    /** 登録済み通貨。 */
    string symbolName;

    /** 最後に確認した価格履歴の準備結果。分析・売買許可とは別。 */
    bool historyReady;

    /** WATCH・PREPARING・STOPPEDの排他的な分類。 */
    string category;

    /** 表示する状態コード。 */
    string status;

    /** 停止・準備待ちの理由。 */
    string reason;

    /** 最後に判定を確定したH1。DB照会済みバーとは別。 */
    datetime finalizedBar;

    /** 通貨別Run ID。 */
    long runId;

    /** 最後に確認したLease期限。 */
    datetime leaseExpiresAt;

    /** 取引状態の読取済みフラグ。brokerへの再照会は行わない。 */
    bool tradeKnown;

    /** 発注中・決済中・復旧待ちも含む管理対象取引。 */
    bool activeTrade;

    /** 最後に確認したTrade状態。 */
    string tradeStatus;

    /** 最後に確認した取引方向。 */
    string tradeSide;

    /** 表示専用の評価損益・保有数を取得できたか。 */
    bool floatingProfitKnown;

    /** この通貨の評価損益とスワップの合計。手数料を除く口座通貨額。 */
    double floatingProfit;

    /** 評価損益取得時点の実保有ポジション数。 */
    int positionCount;

    /** 最後に確認した保護SL。 */
    double stopLoss;

    /** 未反映のSL種別。 */
    string pendingStopLossKind;

    /** 未反映のSL候補価格。 */
    double pendingStopLoss;

    /** 価格表示桁数。 */
    int digits;

    /** 直近の取引エラー。 */
    string tradeError;

    /** この起動内の分析回数。失敗も含む。 */
    ulong analysisCount;

    /** 最後の分析実時間（microseconds）。 */
    ulong lastAnalysisMicros;

    /** 最大の分析実時間（microseconds）。 */
    ulong maxAnalysisMicros;

    /** 最後の分析終了時の実時計。 */
    ulong analysisFinishedMicros;

    /**
     * 未取得状態へ戻す。
     */
    void reset() {
        this.symbolName = "";
        this.historyReady = false;
        this.category = "PREPARING";
        this.status = "REGISTERED";
        this.reason = "";
        this.finalizedBar = 0;
        this.runId = 0;
        this.leaseExpiresAt = 0;
        this.tradeKnown = false;
        this.activeTrade = false;
        this.tradeStatus = "";
        this.tradeSide = "";
        this.floatingProfitKnown = false;
        this.floatingProfit = 0.0;
        this.positionCount = 0;
        this.stopLoss = 0.0;
        this.pendingStopLossKind = "";
        this.pendingStopLoss = 0.0;
        this.digits = 5;
        this.tradeError = "";
        this.analysisCount = 0;
        this.lastAnalysisMicros = 0;
        this.maxAnalysisMicros = 0;
        this.analysisFinishedMicros = 0;
    }
};

/**
 * 全28通貨の画面と定期ログに渡す読取専用の状態。画面用コピーだけに評価損益を補う。
 */
struct H1EaMonitorState : public EaMonitorState {
    /** 固定リスト順の通貨別状態。 */
    H1EaMonitorSymbolState symbols[28];

    /** 今回の起動グループ。 */
    string sessionUid;

    /** LIVEまたはTESTER。 */
    string sourceMode;

    /** 売買開始前の期間。 */
    bool beforeTradeStart;

    /** 高速準備中。 */
    bool fastWarmup;

    /** 最後に設定成功したTimer周期。0は失敗・未設定。 */
    int timerSeconds;

    /** 全対象の評価損益・実保有数を取得できたか。 */
    bool floatingProfitKnown;

    /** 全対象の評価損益とスワップの合計。手数料を除く口座通貨額。 */
    double floatingProfit;

    /** 評価損益取得時点の全対象の実保有ポジション数。 */
    int positionCount;

    /** 評価損益の口座通貨。 */
    string accountCurrency;

    /** 口座通貨の表示小数桁数。 */
    int currencyDigits;

    /** 評価損益を最後に取得したサーバー時刻。 */
    datetime floatingProfitTime;

    /**
     * 全項目を初期化し、前回の表示値を持ち越さない。
     */
    void reset() {
        EaMonitorState::reset();
        for (int i = 0; i < ArraySize(this.symbols); i++) {
            this.symbols[i].reset();
        }

        this.sessionUid = "";
        this.sourceMode = "LIVE";
        this.beforeTradeStart = false;
        this.fastWarmup = false;
        this.timerSeconds = 0;
        this.floatingProfitKnown = false;
        this.floatingProfit = 0.0;
        this.positionCount = 0;
        this.accountCurrency = "";
        this.currencyDigits = 2;
        this.floatingProfitTime = 0;
    }
};

#endif
