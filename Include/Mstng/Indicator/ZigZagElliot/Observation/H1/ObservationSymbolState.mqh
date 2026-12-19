//+------------------------------------------------------------------+
//|                                       ObservationSymbolState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_OBSERVATION_SYMBOL_STATE_MQH
#define MSTNG_ZZE_OBSERVATION_SYMBOL_STATE_MQH

#include <Mstng\Constant\SymbolNameInfoAll.mqh>

/**
 * 1回の観測Runで各通貨の基準足、分析、保存待ちと表示状態を共有する。
 */
class ObservationSymbolState {
public:
    /** 通貨別計測対象バー。0は未検出。 */
    datetime captureTargetBarTimes[];

    /** 通貨別対象バー初検出時の実経過カウンター。0も有効。 */
    ulong captureDetectedTicks[];

    /** 通貨別対象バーの観測用実解析回数。 */
    long captureAnalysisAttempts[];

    /** 現在集計表示している最新H1バー開始時刻。 */
    datetime currentBatchH1BarTime;

    /** 対象シンボル名。 */
    string symbolNames[];

    /** 通貨ごとの現在H1バー開始時刻。 */
    datetime currentH1BarTimes[];

    /** 通貨ごとの最後に検出したH1バー開始時刻。 */
    datetime lastDetectedH1BarTimes[];

    /** 通貨ごとの分析待ちH1バー開始時刻。 */
    datetime pendingAnalysisH1BarTimes[];

    /** 通貨ごとの最後にSnapshotを生成したH1バー開始時刻。 */
    datetime lastCapturedH1BarTimes[];

    /** 通貨ごとの最後に保存したH1バー開始時刻。 */
    datetime lastSavedH1BarTimes[];

    /** 通貨ごとの保存待ちSnapshot数。 */
    int symbolQueuedCounts[];

    /** 通貨ごとの連続分析再試行回数。 */
    int symbolRetryCounts[];

    /** 通貨ごとの初回分析履歴ゲート通過状態。 */
    bool analysisReadyFlags[];

    /** 通貨ごとにTESTER事前分析が成功したH1バー開始時刻。 */
    datetime testerPreflightH1BarTimes[];

    /** 通貨ごとにTESTER事前分析を試行したH1バー開始時刻。 */
    datetime testerPreflightAttemptH1BarTimes[];

    /** 通貨ごとの状態コード。 */
    string symbolStatusCodes[];

    /** 通貨ごとの補足メッセージ。 */
    string symbolMessages[];

    /**
     * 28通貨の状態配列を初期化する。
     */
    void initializeStateArrays(SymbolNameInfoAll *fromSymbols, const bool fromM5) {
        this.m5 = fromM5;
        int total = fromSymbols.size();
        ArrayResize(this.captureTargetBarTimes, total);
        ArrayResize(this.captureDetectedTicks, total);
        ArrayResize(this.captureAnalysisAttempts, total);
        ArrayResize(this.symbolNames, total);
        ArrayResize(this.currentH1BarTimes, total);
        ArrayResize(this.lastDetectedH1BarTimes, total);
        ArrayResize(this.pendingAnalysisH1BarTimes, total);
        ArrayResize(this.lastCapturedH1BarTimes, total);
        ArrayResize(this.lastSavedH1BarTimes, total);
        ArrayResize(this.symbolQueuedCounts, total);
        ArrayResize(this.symbolRetryCounts, total);
        ArrayResize(this.analysisReadyFlags, total);
        ArrayResize(this.testerPreflightH1BarTimes, total);
        ArrayResize(this.testerPreflightAttemptH1BarTimes, total);
        ArrayResize(this.symbolStatusCodes, total);
        ArrayResize(this.symbolMessages, total);

        for (int i = 0; i < total; i++) {
            SymbolNameInfo *info =
                fromSymbols.getSymbolNameInfo(i);
            this.captureTargetBarTimes[i] = 0;
            this.captureDetectedTicks[i] = 0;
            this.captureAnalysisAttempts[i] = 0;
            this.symbolNames[i] = info.symbolName;
            this.currentH1BarTimes[i] = 0;
            this.lastDetectedH1BarTimes[i] = 0;
            this.pendingAnalysisH1BarTimes[i] = 0;
            this.lastCapturedH1BarTimes[i] = 0;
            this.lastSavedH1BarTimes[i] = 0;
            this.symbolQueuedCounts[i] = 0;
            this.symbolRetryCounts[i] = 0;
            this.analysisReadyFlags[i] = false;
            this.testerPreflightH1BarTimes[i] = 0;
            this.testerPreflightAttemptH1BarTimes[i] = 0;
            this.symbolStatusCodes[i] = "BASE";
            this.symbolMessages[i] = "初期化中";
        }
    }

    /**
     * 通貨状態用の動的配列を解放する。
     */
    void clearStateArrays() {
        ArrayResize(this.captureTargetBarTimes, 0);
        ArrayResize(this.captureDetectedTicks, 0);
        ArrayResize(this.captureAnalysisAttempts, 0);
        ArrayResize(this.symbolNames, 0);
        ArrayResize(this.currentH1BarTimes, 0);
        ArrayResize(this.lastDetectedH1BarTimes, 0);
        ArrayResize(this.pendingAnalysisH1BarTimes, 0);
        ArrayResize(this.lastCapturedH1BarTimes, 0);
        ArrayResize(this.lastSavedH1BarTimes, 0);
        ArrayResize(this.symbolQueuedCounts, 0);
        ArrayResize(this.symbolRetryCounts, 0);
        ArrayResize(this.analysisReadyFlags, 0);
        ArrayResize(this.testerPreflightH1BarTimes, 0);
        ArrayResize(this.testerPreflightAttemptH1BarTimes, 0);
        ArrayResize(this.symbolStatusCodes, 0);
        ArrayResize(this.symbolMessages, 0);
    }

    /**
     * 実シンボル名から状態配列インデックスを取得する。
     *
     * @param fromSymbolName 実シンボル名
     * @return インデックス。存在しない場合-1
     */
    int findSymbolIndex(const string fromSymbolName) {
        for (int i = 0; i < ArraySize(this.symbolNames); i++) {
            if (this.symbolNames[i] == fromSymbolName) {
                return i;
            }
        }

        return -1;
    }

    /**
     * Snapshotのキュー追加成功後に分析待ちを解除し、DB保存待ちへ移す。
     *
     * @param fromIndex 対象通貨インデックス
     * @param fromBarTime 生成したSnapshotの対象足開始時刻
     */
    void markCaptured(const int fromIndex, const datetime fromBarTime) {
        this.analysisReadyFlags[fromIndex] = true;
        this.pendingAnalysisH1BarTimes[fromIndex] = 0;
        this.lastCapturedH1BarTimes[fromIndex] = fromBarTime;
        this.symbolQueuedCounts[fromIndex]++;
        this.symbolRetryCounts[fromIndex] = 0;
        this.setSymbolStatus(fromIndex, "DB", "Snapshot生成済み");
    }

    /**
     * 通貨ごとの状態コードと補足メッセージを更新する。
     *
     * @param fromIndex 対象通貨インデックス
     * @param fromStatusCode 状態コード
     * @param fromMessage 補足メッセージ
     */
    void setSymbolStatus(
        const int fromIndex,
        const string fromStatusCode,
        const string fromMessage
    ) {
        this.symbolStatusCodes[fromIndex] = fromStatusCode;
        string message = fromMessage;
        if (this.m5) {
            StringReplace(message, "H1", "M5");
        }
        this.symbolMessages[fromIndex] = message;
    }

    /**
     * 初回分析履歴ゲートを通過した通貨数を取得する。
     *
     * @return 準備済み通貨数
     */
    int getReadyCount() const {
        int count = 0;

        for (int i = 0; i < ArraySize(this.analysisReadyFlags); i++) {
            if (this.analysisReadyFlags[i]) {
                count++;
            }
        }

        return count;
    }

private:
    /** 状態メッセージ内の基準足をM5に置換する場合true。 */
    bool m5;
};

#endif // MSTNG_ZZE_OBSERVATION_SYMBOL_STATE_MQH
