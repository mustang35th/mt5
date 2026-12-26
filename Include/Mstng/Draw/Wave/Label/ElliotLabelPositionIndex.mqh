//+------------------------------------------------------------------+
//|                                     ElliotLabelPositionIndex.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_LABEL_POSITION_INDEX_MQH
#define MSTNG_DRAW_ELLIOT_LABEL_POSITION_INDEX_MQH

#include <Mstng\Draw\Wave\Label\ElliotLabelCoordinateCache.mqh>

/** 基準点と時間足別の逆変換結果に共通の最大件数。 */
#define ELLIOT_LABEL_POSITION_CAPACITY 512

/**
 * 基準点から指定ピクセルだけ上下に移動した価格。上下FITによる端の補正前に保持する。
 */
struct ElliotLabelOffset {
    /** 基準点の参照元時間足。 */
    ENUM_TIMEFRAMES timeFrame;

    /** 逆変換に成功した場合true。 */
    bool ready;

    /** 基準点からの上下移動量。 */
    int distance;

    /** 逆変換後の価格。 */
    double price;
};

/**
 * 波動点の時刻から候補を探し、前回の未使用枠を再利用する。
 */
class ElliotLabelPositionIndex {
public:
    /**
     * 基準点をすべて無効にする。
     */
    void reset() {
        this.nextIndex = 0;
        this.firstFree = -1;
        ArrayInitialize(this.heads, -1);
    }

    /**
     * 指定時刻と同じ区分の先頭を返す。
     */
    int first(const datetime fromTime) {
        return this.heads[this.bucket(fromTime)];
    }

    /**
     * 次の照合候補を返す。
     */
    int nextCandidate(const int fromIndex) {
        return this.links[fromIndex];
    }

    /**
     * 一致した基準点を次の描画に引き継ぐ。
     */
    void markUsed(const int fromIndex) {
        this.used[fromIndex] = true;
    }

    /**
     * 描画要求を一括再利用した時間足の基準点を、個別描画時と同様に引き継ぐ。
     * 空き枠には旧時間足が残るため、現在の索引につながる点だけを対象にする。
     */
    void retainFrame(const ENUM_TIMEFRAMES fromTimeFrame, const ElliotLabelOffset &fromOffsets[]) {
        for (int i = 0; i < ArraySize(this.heads); i++) {
            for (int j = this.heads[i]; j >= 0; j = this.links[j]) {
                if (fromOffsets[j].timeFrame == fromTimeFrame) {
                    this.markUsed(j);
                }
            }
        }
    }

    /**
     * 新しい基準点を登録する。満杯のときはキャッシュせず描画を続ける。
     */
    int allocate(const datetime fromTime) {
        int slot = -1;
        if (this.firstFree >= 0) {
            slot = this.firstFree;
            this.firstFree = this.links[slot];
        } else if (this.nextIndex < ArraySize(this.links)) {
            slot = this.nextIndex++;
        } else {
            return -1;
        }

        this.used[slot] = true;
        this.link(slot, fromTime);

        return slot;
    }

    /**
     * 前回使用した有効な点だけを索引へ戻す。未使用の位置は新しい波動点に割り当てる。
     */
    void rebuildIndex(const ElliotLabelCoordinateCache &fromPoints) {
        ArrayInitialize(this.heads, -1);
        this.firstFree = -1;
        for (int i = this.nextIndex - 1; i >= 0; i--) {
            datetime barTime = fromPoints.getBarTime(i);
            if (barTime > 0 && this.used[i]) {
                this.link(i, barTime);
            } else {
                this.links[i] = this.firstFree;
                this.firstFree = i;
            }

            this.used[i] = false;
        }
    }

private:
    /** 時刻から候補を探す索引。各時間足の秒数と共通因数を持たない素数で分散する。 */
    int heads[521];

    /** 前回未使用または表示条件変更で無効になった空き領域の先頭。 */
    int firstFree;

    /** 未割当領域の先頭。 */
    int nextIndex;

    /** 時刻別の候補または空き領域の次の添字。 */
    int links[ELLIOT_LABEL_POSITION_CAPACITY];

    /** 今回の描画で参照した基準点。 */
    bool used[ELLIOT_LABEL_POSITION_CAPACITY];

    /**
     * 時刻から索引の区分を返す。
     */
    int bucket(const datetime fromTime) {
        return (int)((long)fromTime % ArraySize(this.heads));
    }

    /**
     * 基準点を同じ区分の先頭に登録する。
     */
    void link(const int fromIndex, const datetime fromTime) {
        int key = this.bucket(fromTime);
        this.links[fromIndex] = this.heads[key];
        this.heads[key] = fromIndex;
    }
};

#endif // MSTNG_DRAW_ELLIOT_LABEL_POSITION_INDEX_MQH
