//+------------------------------------------------------------------+
//|                                     ElliotBarProcessingState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_BAR_PROCESSING_STATE_MQH
#define MSTNG_ELLIOT_BAR_PROCESSING_STATE_MQH

#include <Mstng\Indicator\ZigZagElliot\ElliotUpdateResult.mqh>

/**
 * 新規足の重複判定と、テスター進捗・順位待機が参照する処理済み時刻を管理する。
 */
class ElliotBarProcessingState {
public:
    /**
     * 初期化時と終了時に処理済み時刻を解除する。
     */
    void reset() {
        this.lastProcessedTime = 0;
    }

    /**
     * 最後に処理を終えた足と同じ時刻か判定する。
     */
    bool isProcessed(const datetime fromBarTime) const {
        return this.lastProcessedTime == fromBarTime;
    }

    /**
     * アラート判定を終えた足と順位待機が期限切れになった足だけを確定する。
     * 分析失敗やデータ待ちでは同じ足を再試行できるようにする。
     */
    void finish(const datetime fromBarTime, const ElliotUpdateResult fromResult) {
        if (fromResult == updateNewBar || fromResult == updateRankExpired) {
            this.lastProcessedTime = fromBarTime;
        }
    }

    /**
     * 最後に処理を終えた足の開始時刻を返す。
     */
    datetime getLastProcessedTime() const {
        return this.lastProcessedTime;
    }

private:
    /** 最後に処理を終えた足の開始時刻。未処理時は0。 */
    datetime lastProcessedTime;
};

#endif // MSTNG_ELLIOT_BAR_PROCESSING_STATE_MQH
