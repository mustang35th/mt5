//+------------------------------------------------------------------+
//|                             H1ObservationRepresentativeCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_H1_OBSERVATION_REPRESENTATIVE_CACHE_MQH
#define MSTNG_DRAW_H1_OBSERVATION_REPRESENTATIVE_CACHE_MQH

#include <Mstng\Database\Query\H1ObservationRepresentative.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>

/**
 * 時刻昇順のM5観測から表示足ごとの代表記録を選択し、添字一覧を保持する。
 * 描画と前後移動で共用し、観測配列の更新前に無効化する。
 */
class H1ObservationRepresentativeCache {
public:
    /**
     * 代表一覧を保持しない状態で初期化する。
     */
    H1ObservationRepresentativeCache() {
        this.clear();
    }

    /**
     * 配列の更新前に呼び、次のprepareで代表一覧を再構築する。
     * 同じ件数の内容変更でも呼出側で無効化する。
     */
    void invalidate() {
        this.hourRepresentativesReady = false;
    }

    /**
     * 代表一覧と構築状態を解放する。
     */
    void clear() {
        ArrayFree(this.hourRepresentativeIndexes);
        this.hourRepresentativeCount = 0;
        this.hourRecordCount = 0;
        this.invalidate();
    }

    /**
     * 無効化または件数・時間足変更時だけ代表一覧を構築する。
     * @param fromRecords 時刻昇順のM5観測。未記録枠も含む。
     * @return 一覧を使用できる場合true。領域確保失敗時はfalse。
     */
    bool prepare(const M5ObservationHistoryRecord &fromRecords[], const int fromSeconds = 3600) {
        int recordCount = ArraySize(fromRecords);
        if (this.hourRepresentativesReady && this.hourRecordCount == recordCount && this.barSeconds == fromSeconds) {
            return true;
        }

        this.hourRepresentativesReady = false;
        this.hourRepresentativeCount = 0;
        if (ArrayResize(this.hourRepresentativeIndexes, recordCount) != recordCount) {
            return false;
        }

        for (int i = 0; i < recordCount; i++) {
            int recordIndex = H1ObservationRepresentative::hourRepresentativeIndex(fromRecords, i, fromSeconds);
            if (recordIndex >= 0) {
                this.hourRepresentativeIndexes[this.hourRepresentativeCount] = recordIndex;
                this.hourRepresentativeCount++;
            }
        }

        this.hourRecordCount = recordCount;
        this.barSeconds = fromSeconds;
        this.hourRepresentativesReady = true;

        return true;
    }

    /**
     * 有効な代表一覧の件数を返す。未準備・無効化後は0。
     */
    int getCount() {
        if (!this.hourRepresentativesReady) {
            return 0;
        }

        return this.hourRepresentativeCount;
    }

    /**
     * 代表一覧の位置に対応する観測配列の添字を返す。
     * @return 未準備または範囲外の場合は-1。
     */
    int getRecordIndex(const int fromIndex) {
        if (!this.hourRepresentativesReady || fromIndex < 0 || fromIndex >= this.hourRepresentativeCount) {
            return -1;
        }

        return this.hourRepresentativeIndexes[fromIndex];
    }

private:
    /** 表示足ごとの代表観測の添字。開始枠が未記録でもその添字を保持する。 */
    int hourRepresentativeIndexes[];

    /** 有効な代表一覧の件数。 */
    int hourRepresentativeCount;

    /** 一覧構築時の観測配列件数。 */
    int hourRecordCount;

    /** 代表選択に使った表示足の秒数。 */
    int barSeconds;

    /** 観測配列に対応する一覧が構築済みの場合true。 */
    bool hourRepresentativesReady;
};

#endif // MSTNG_DRAW_H1_OBSERVATION_REPRESENTATIVE_CACHE_MQH
