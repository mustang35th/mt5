//+------------------------------------------------------------------+
//|                             H1ObservationRepresentativeCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_H1_OBSERVATION_REPRESENTATIVE_CACHE_MQH
#define MSTNG_DRAW_H1_OBSERVATION_REPRESENTATIVE_CACHE_MQH

#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>

/**
 * 時刻昇順のM5観測からH1ごとの代表記録を選択し、添字一覧を保持する。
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
     * 無効化または件数変更時だけ代表一覧を構築する。
     * @param fromRecords 時刻昇順のM5観測。未記録枠も含む。
     * @return 一覧を使用できる場合true。領域確保失敗時はfalse。
     */
    bool prepare(const M5ObservationHistoryRecord &fromRecords[]) {
        int recordCount = ArraySize(fromRecords);
        if (this.hourRepresentativesReady && this.hourRecordCount == recordCount) {
            return true;
        }

        this.hourRepresentativesReady = false;
        this.hourRepresentativeCount = 0;
        if (ArrayResize(this.hourRepresentativeIndexes, recordCount) != recordCount) {
            return false;
        }

        for (int i = 0; i < recordCount; i++) {
            int recordIndex = hourRepresentativeIndex(fromRecords, i);
            if (recordIndex >= 0) {
                this.hourRepresentativeIndexes[this.hourRepresentativeCount] = recordIndex;
                this.hourRepresentativeCount++;
            }
        }

        this.hourRecordCount = recordCount;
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
    /** H1ごとの代表観測の添字。全枠未記録の時間帯も先頭枠を保持する。 */
    int hourRepresentativeIndexes[];

    /** 有効な代表一覧の件数。 */
    int hourRepresentativeCount;

    /** 一覧構築時の観測配列件数。 */
    int hourRecordCount;

    /** 観測配列に対応する一覧が構築済みの場合true。 */
    bool hourRepresentativesReady;

    /**
     * H1枠の先頭で、最後に取得した保存観測を選ぶ。
     * 取得時刻が同じ場合はIDが大きい記録、全枠未記録なら先頭枠を選ぶ。
     * 取得時刻が未記録の場合はM5足時刻を使う。
     */
    static int hourRepresentativeIndex(const M5ObservationHistoryRecord &fromRecords[], const int fromIndex) {
        if (fromIndex < 0 || fromIndex >= ArraySize(fromRecords)) {
            return -1;
        }

        datetime hour = fromRecords[fromIndex].barTime / 3600 * 3600;
        if (fromIndex > 0 && fromRecords[fromIndex - 1].barTime / 3600 * 3600 == hour) {
            return -1;
        }

        int selected = fromIndex;
        datetime selectedTime = 0;
        for (int i = fromIndex; i < ArraySize(fromRecords); i++) {
            if (fromRecords[i].barTime / 3600 * 3600 != hour) {
                break;
            }
            if (fromRecords[i].id <= 0) {
                continue;
            }

            datetime captureTime = fromRecords[i].captureTime;
            if (captureTime <= 0) {
                captureTime = fromRecords[i].barTime;
            }
            if (fromRecords[selected].id <= 0 || captureTime > selectedTime
                    || (captureTime == selectedTime && fromRecords[i].id > fromRecords[selected].id)) {
                selected = i;
                selectedTime = captureTime;
            }
        }

        return selected;
    }
};

#endif // MSTNG_DRAW_H1_OBSERVATION_REPRESENTATIVE_CACHE_MQH
