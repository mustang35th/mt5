//+------------------------------------------------------------------+
//|                                    M5ObservationRecordCounts.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_RECORD_COUNTS_MQH
#define MSTNG_M5_OBSERVATION_RECORD_COUNTS_MQH

#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>

/**
 * 保存M5観測の表示件数と、そのうち過去Runから補完した件数を同じ基準で増減する。
 */
class M5ObservationRecordCounts {
public:
    /**
     * 表示の消去時と全件再構築の開始時に両件数を初期化する。
     */
    void reset() {
        this.matched = 0;
        this.supplemented = 0;
    }

    /**
     * 表示枠に反映した観測を加算する。
     */
    void add(const M5ObservationHistoryRecord &fromRecord) {
        this.adjust(fromRecord, 1);
    }

    /**
     * 差分更新で置き換える前の観測を減算する。
     */
    void remove(const M5ObservationHistoryRecord &fromRecord) {
        this.adjust(fromRecord, -1);
    }

    /**
     * 保存済みの観測件数を返す。
     */
    int getMatched() const {
        return this.matched;
    }

    /**
     * 保存済みのうち過去Runからの補完件数を返す。
     */
    int getSupplemented() const {
        return this.supplemented;
    }

private:
    /** 未収録枠を除く表示件数。 */
    int matched;

    /** 過去Runからの補完件数。 */
    int supplemented;

    /**
     * 未収録枠を除外し、保存元のRunに応じて件数を増減する。
     */
    void adjust(const M5ObservationHistoryRecord &fromRecord, const int fromDelta) {
        if (fromRecord.id <= 0) {
            return;
        }

        this.matched += fromDelta;
        if (fromRecord.isPreviousRun) {
            this.supplemented += fromDelta;
        }
    }
};

#endif // MSTNG_M5_OBSERVATION_RECORD_COUNTS_MQH
