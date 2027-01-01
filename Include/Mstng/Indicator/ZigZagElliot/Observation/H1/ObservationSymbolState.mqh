//+------------------------------------------------------------------+
//|                                       ObservationSymbolState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_OBSERVATION_SYMBOL_STATE_MQH
#define MSTNG_ZZE_OBSERVATION_SYMBOL_STATE_MQH

#include <Mstng\Constant\SymbolNameInfoAll.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationLogFormat.mqh>

/**
 * 1回の観測Runで各通貨の基準足、分析、保存待ちと表示状態を共有する。
 */
class ObservationSymbolState {
public:
    /** 固定された観測基準足の表示名。 */
    string anchorTimeFrameText;

    /** 通貨別計測対象バー。0は未検出。 */
    datetime captureTargetBarTimes[];

    /** 通貨別対象バー初検出時の実経過カウンター。0も有効。 */
    ulong captureDetectedTicks[];

    /** 通貨別対象バーの観測用実解析回数。 */
    long captureAnalysisAttempts[];

    /** 現在集計表示している最新の基準足の開始時刻。 */
    datetime currentBatchAnchorBarTime;

    /** 対象シンボル名。 */
    string symbolNames[];

    /** 各通貨の現在の基準足の開始時刻。 */
    datetime currentAnchorBarTimes[];

    /** 通貨ごとの最後に検出した基準足の開始時刻。 */
    datetime lastDetectedAnchorBarTimes[];

    /** 通貨ごとの分析待ちの基準足の開始時刻。 */
    datetime pendingAnalysisAnchorBarTimes[];

    /** 通貨ごとの最後にSnapshotを生成した基準足の開始時刻。 */
    datetime lastCapturedAnchorBarTimes[];

    /** 通貨ごとの最後に保存した基準足の開始時刻。 */
    datetime lastSavedAnchorBarTimes[];

    /** 通貨ごとの保存待ちSnapshot数。 */
    int symbolQueuedCounts[];

    /** 通貨ごとの連続分析再試行回数。 */
    int symbolRetryCounts[];

    /** 通貨ごとの初回分析履歴ゲート通過状態。 */
    bool analysisReadyFlags[];

    /** 通貨ごとにTESTER事前分析が成功した基準足の開始時刻。 */
    datetime testerPreflightAnchorBarTimes[];

    /** 通貨ごとにTESTER事前分析を試行した基準足の開始時刻。 */
    datetime testerPreflightAttemptAnchorBarTimes[];

    /** 通貨ごとの状態コード。 */
    string symbolStatusCodes[];

    /** 通貨ごとの補足メッセージ。 */
    string symbolMessages[];

    /**
     * 28通貨の状態配列を初期化する。
     */
    void initializeStateArrays(SymbolNameInfoAll *fromSymbols, const bool fromM5) {
        this.anchorTimeFrameText = ObservationLogFormat::getAnchorTimeFrameText(fromM5);
        int total = fromSymbols.size();
        ArrayResize(this.captureTargetBarTimes, total);
        ArrayResize(this.captureDetectedTicks, total);
        ArrayResize(this.captureAnalysisAttempts, total);
        ArrayResize(this.symbolNames, total);
        ArrayResize(this.currentAnchorBarTimes, total);
        ArrayResize(this.lastDetectedAnchorBarTimes, total);
        ArrayResize(this.pendingAnalysisAnchorBarTimes, total);
        ArrayResize(this.lastCapturedAnchorBarTimes, total);
        ArrayResize(this.lastSavedAnchorBarTimes, total);
        ArrayResize(this.symbolQueuedCounts, total);
        ArrayResize(this.symbolRetryCounts, total);
        ArrayResize(this.analysisReadyFlags, total);
        ArrayResize(this.testerPreflightAnchorBarTimes, total);
        ArrayResize(this.testerPreflightAttemptAnchorBarTimes, total);
        ArrayResize(this.symbolStatusCodes, total);
        ArrayResize(this.symbolMessages, total);

        for (int i = 0; i < total; i++) {
            SymbolNameInfo *info =
                fromSymbols.getSymbolNameInfo(i);
            this.captureTargetBarTimes[i] = 0;
            this.captureDetectedTicks[i] = 0;
            this.captureAnalysisAttempts[i] = 0;
            this.symbolNames[i] = info.symbolName;
            this.currentAnchorBarTimes[i] = 0;
            this.lastDetectedAnchorBarTimes[i] = 0;
            this.pendingAnalysisAnchorBarTimes[i] = 0;
            this.lastCapturedAnchorBarTimes[i] = 0;
            this.lastSavedAnchorBarTimes[i] = 0;
            this.symbolQueuedCounts[i] = 0;
            this.symbolRetryCounts[i] = 0;
            this.analysisReadyFlags[i] = false;
            this.testerPreflightAnchorBarTimes[i] = 0;
            this.testerPreflightAttemptAnchorBarTimes[i] = 0;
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
        ArrayResize(this.currentAnchorBarTimes, 0);
        ArrayResize(this.lastDetectedAnchorBarTimes, 0);
        ArrayResize(this.pendingAnalysisAnchorBarTimes, 0);
        ArrayResize(this.lastCapturedAnchorBarTimes, 0);
        ArrayResize(this.lastSavedAnchorBarTimes, 0);
        ArrayResize(this.symbolQueuedCounts, 0);
        ArrayResize(this.symbolRetryCounts, 0);
        ArrayResize(this.analysisReadyFlags, 0);
        ArrayResize(this.testerPreflightAnchorBarTimes, 0);
        ArrayResize(this.testerPreflightAttemptAnchorBarTimes, 0);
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
        this.pendingAnalysisAnchorBarTimes[fromIndex] = 0;
        this.lastCapturedAnchorBarTimes[fromIndex] = fromBarTime;
        this.symbolQueuedCounts[fromIndex]++;
        this.symbolRetryCounts[fromIndex] = 0;
        this.setSymbolStatus(fromIndex, "DB", "Snapshot生成済み");
    }

    /**
     * 観測の再試行を1回記録し、呼び出し元が決めた待機・再試行・エラー状態を表示する。
     */
    void markObservationRetry(const int fromIndex, const string fromStatusCode, const string fromMessage) {
        this.symbolRetryCounts[fromIndex]++;
        this.setSymbolStatus(fromIndex, fromStatusCode, fromMessage);
    }

    /**
     * 保存失敗時は対象通貨の待ち件数を維持して再試行回数を反映する。
     */
    void markSaveRetry(const string fromSymbolName, const int fromRetryCount) {
        int index = this.findSymbolIndex(fromSymbolName);
        if (index < 0) {
            return;
        }

        this.symbolRetryCounts[index] = fromRetryCount;
        this.setSymbolStatus(index, "DB", "DB保存を再試行");
    }

    /**
     * 通常観測の保存成功を反映し、同じ通貨に後続の保存待ちがあれば待機状態を維持する。
     */
    void markSaved(const string fromSymbolName, const datetime fromBarTime, const string fromSavedMessage) {
        int index = this.findSymbolIndex(fromSymbolName);
        if (index < 0) {
            return;
        }

        if (this.symbolQueuedCounts[index] > 0) {
            this.symbolQueuedCounts[index]--;
        }

        // 前年分の再試行が新年の保存より後に完了しても、最新時刻は戻さない。
        if (fromBarTime > this.lastSavedAnchorBarTimes[index]) {
            this.lastSavedAnchorBarTimes[index] = fromBarTime;
        }

        this.symbolRetryCounts[index] = 0;
        if (this.symbolQueuedCounts[index] > 0) {
            this.setSymbolStatus(index, "DB", "後続Snapshotを保存待ち");
        } else {
            this.setSymbolStatus(index, "OK", fromSavedMessage);
        }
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
        this.symbolMessages[fromIndex] = fromMessage;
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
};

#endif // MSTNG_ZZE_OBSERVATION_SYMBOL_STATE_MQH
