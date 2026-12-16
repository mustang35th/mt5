//+------------------------------------------------------------------+
//|                                 H1ElliotObservationQueueItem.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef MSTNG_ZZE_H1_OBSERVATION_QUEUE_ITEM_MQH
#define MSTNG_ZZE_H1_OBSERVATION_QUEUE_ITEM_MQH

#include <Mstng\ExpertAdvisor\Snapshot\ZigZagElliotObservationSnapshot.mqh>
#include <Mstng\Indicator\ZigZagElliot\Correction\M5ObservationCorrectionItem.mqh>
#include <Object.mqh>

/**
 * DB保存待ちのH1・M5 Elliott観測Snapshotを表すキュー要素。
 *
 * 分析後の値を固定して保持し、保存失敗時も再分析で内容を変更しない。
 */
class H1ElliotObservationQueueItem : public CObject {
public:
    /** 保存対象シンボル。 */
    string symbolName;

    /** 観測対象の基準バー開始時刻。H1またはM5。 */
    datetime anchorBarTime;

    /** DB保存失敗回数。 */
    int retryCount;

    /** 固定済み観測Snapshot。 */
    ZigZagElliotObservationSnapshot snapshot;

    /** M5補正の固定値。無効時はNULL。所有権を持つ。 */
    M5ObservationCorrectionItem *correction;

    /** 通常観測の保存完了。保存後は補正専用FIFOへ所有権を移す。 */
    bool observationSaved;

    /** 補正と関連付ける保存済み元観測のID・Run・ハッシュを照合済み。 */
    bool correctionSourceVerified;

    /**
     * 空のキュー要素として初期化する。
     */
    H1ElliotObservationQueueItem() {
        this.symbolName = "";
        this.anchorBarTime = 0;
        this.retryCount = 0;
        this.snapshot.clear();
        this.correction = NULL;
        this.observationSaved = false;
        this.correctionSourceVerified = false;
    }

    /**
     * 固定済みの補正パネルを解放する。
     */
    ~H1ElliotObservationQueueItem() {
        if (this.correction != NULL) {
            delete this.correction;
            this.correction = NULL;
        }
    }
};

#endif // MSTNG_ZZE_H1_OBSERVATION_QUEUE_ITEM_MQH
