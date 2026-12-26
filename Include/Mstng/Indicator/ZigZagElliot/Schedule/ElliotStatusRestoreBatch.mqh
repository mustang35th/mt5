//+------------------------------------------------------------------+
//|                                     ElliotStatusRestoreBatch.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_STATUS_RESTORE_BATCH_MQH
#define MSTNG_ELLIOT_STATUS_RESTORE_BATCH_MQH

#include <Mstng\Indicator\ZigZagElliot\Chart\ZigZagElliotSavedDisplays.mqh>

/**
 * 優先分析または保存アラートの処理中に発生する保存観測の状態欄の復元をまとめる。
 * 保留を解除しても復元要求は残し、次の保存観測更新で一度だけ反映する。
 */
class ElliotStatusRestoreBatch {
public:
    /**
     * 今回の処理で復元をまとめる場合だけ保留を開始する。
     */
    ElliotStatusRestoreBatch(ZigZagElliotSavedDisplays *fromSaved, const bool fromEnabled) {
        this.saved = NULL;
        if (fromEnabled && fromSaved != NULL) {
            this.saved = fromSaved;
            this.saved.batchStatusRestore(true);
        }
    }

    /**
     * 途中終了時も保留を解除する。
     */
    ~ElliotStatusRestoreBatch() {
        this.finish();
    }

    /**
     * 後続の保存観測更新や計測に入る前に解除する。二度目以降は何もしない。
     */
    void finish() {
        if (this.saved != NULL) {
            this.saved.batchStatusRestore(false);
            this.saved = NULL;
        }
    }

private:
    /** 今回保留した保存表示。所有権は呼出側にある。 */
    ZigZagElliotSavedDisplays *saved;
};

#endif // MSTNG_ELLIOT_STATUS_RESTORE_BATCH_MQH
