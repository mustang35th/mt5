//+------------------------------------------------------------------+
//|                                  ElliotEntryBackgroundResult.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_ENTRY_BACKGROUND_RESULT_MQH
#define MSTNG_ELLIOT_ENTRY_BACKGROUND_RESULT_MQH

#include <Mstng\ExpertAdvisor\Alert\Mtf3In3AlertResult.mqh>
#include <Mstng\ExpertAdvisor\Entry\ElliotEntryReason.mqh>

/**
 * 今回のM1・M5アラート判定からチャート背景とMonitorへ渡す表示状態。
 */
struct ElliotEntryBackgroundResult {
    /** 買い方向の場合true。 */
    bool isBuy;

    /** ZigZag確定またはGMMAの成立を待つ場合true。 */
    bool isPreparing;

    /** 今回の対象足に新規ENTRYが発生した場合true。 */
    bool isEntry;

    /** H1親波の値幅制限で今回のENTRYを見送った場合true。 */
    bool isH1RangeRejected;

    /**
     * アラート未成立時の準備方向を反映する。方向なしは背景の対象外とする。
     */
    void applyPreparation(const int fromDirection) {
        this.isPreparing = fromDirection != 0;
        this.isBuy = fromDirection > 0;
        this.isEntry = false;
        this.isH1RangeRejected = false;
    }

    /**
     * アラート時の方向とENTRY結果を反映し、準備中の表示を解除する。
     */
    void applyAlert(const Mtf3In3AlertResult &fromResult) {
        this.isPreparing = false;
        this.isBuy = fromResult.isBuy;
        this.isEntry = fromResult.isEntry;
        this.isH1RangeRejected = fromResult.isAlert && !fromResult.isEntry
            && fromResult.entryResult == ElliotEntryReason::H1_RANGE_REJECTED;
    }
};

#endif // MSTNG_ELLIOT_ENTRY_BACKGROUND_RESULT_MQH
