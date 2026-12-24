//+------------------------------------------------------------------+
//|                               M5ObservationVisibleRangeCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_VISIBLE_RANGE_CACHE_MQH
#define MSTNG_M5_OBSERVATION_VISIBLE_RANGE_CACHE_MQH

#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationRefreshInterval.mqh>

/**
 * 同じ表示状態・チャート足・履歴本数の可視範囲を最大30秒保持する。
 * 表示変更は呼出側で強制更新し、イベントを受け取れない場合も期限で再確認する。
 */
class M5ObservationVisibleRangeCache {
public:
    /**
     * 未取得の状態で初期化する。
     */
    M5ObservationVisibleRangeCache() {
        this.invalidate();
    }

    /**
     * 再取得前・初期化時に、以前の範囲の再利用を解除する。
     */
    void invalidate() {
        this.valid = false;
    }

    /**
     * 有効期限内で足・履歴本数が同じ場合だけ、成功済みの範囲を返す。
     */
    bool tryGet(const ulong fromNowTick, const datetime fromBarTime, const int fromBarCount,
            const bool fromForce, datetime &fromStart, datetime &fromEnd, bool &fromLimited) {
        if (!this.valid || fromForce || fromBarTime <= 0 || fromBarCount <= 0
                || fromBarTime != this.barTime || fromBarCount != this.barCount
                || this.rangeRevision != DrawChartViewCache::getRangeRevision()
                || fromNowTick < this.capturedTick
                || fromNowTick - this.capturedTick >= M5_OBSERVATION_RANGE_CACHE_MS) {
            return false;
        }

        fromStart = this.startTime;
        fromEnd = this.endTime;
        fromLimited = this.limited;

        return true;
    }

    /**
     * 取得に成功した範囲と、その取得時点のチャート足・履歴本数を保持する。
     * キャッシュ利用時は期限を延長しない。
     */
    void store(const ulong fromNowTick, const datetime fromBarTime, const int fromBarCount,
            const datetime fromStart, const datetime fromEnd, const bool fromLimited) {
        this.valid = fromBarTime > 0 && fromBarCount > 0 && fromStart > 0 && fromEnd > fromStart;
        this.rangeRevision = DrawChartViewCache::getRangeRevision();
        this.capturedTick = fromNowTick;
        this.barTime = fromBarTime;
        this.barCount = fromBarCount;
        this.startTime = fromStart;
        this.endTime = fromEnd;
        this.limited = fromLimited;
    }

private:
    /** 表示範囲を取得したときのチャート更新番号。 */
    long rangeRevision;

    /** 成功済みの範囲がある場合true。 */
    bool valid;

    /** 最後の範囲取得を開始した単調時計。 */
    ulong capturedTick;

    /** 取得時のチャート現在足。 */
    datetime barTime;

    /** 取得時のチャート履歴本数。 */
    int barCount;

    /** 保存観測の取得開始時刻。 */
    datetime startTime;

    /** 保存観測の取得終了時刻。含まない。 */
    datetime endTime;

    /** 可視範囲が表示件数上限で制限されている場合true。 */
    bool limited;
};

#endif
