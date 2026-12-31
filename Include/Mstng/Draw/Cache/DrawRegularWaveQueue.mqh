//+------------------------------------------------------------------+
//|                                         DrawRegularWaveQueue.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_REGULAR_WAVE_QUEUE_MQH
#define MSTNG_DRAW_REGULAR_WAVE_QUEUE_MQH

#include <Mstng\Common\DrawSyncPolicy.mqh>
#include <Mstng\Common\DrawWorkload.mqh>

/** 判定から通常描画までの最小待機時間（ミリ秒）。 */
const ulong regularWaveMinimumMs = 250;

/** 通常描画の待機時間を分けるタイマー間隔（ミリ秒）。 */
const ulong regularWaveStepMs = 1000;

/** 通常描画を分散する段階数。 */
const ulong regularWaveSlots = 3;

/**
 * 背面の通常M1描画を1件だけ予約する。分析結果への参照は保持しない。
 */
class DrawRegularWaveQueue {
public:
    /**
     * 新規足の判定を終えたチャートごとに次の1～3回目のタイマーへ分散する。
     */
    void schedule(const datetime fromBar) {
        this.barTime = fromBar;
        this.queuedAt = GetTickCount64();
        this.delay = regularWaveMinimumMs + (DrawSyncPolicy::getDisplayShift() % regularWaveSlots) * regularWaveStepMs;
        DrawWorkload::recordCheck(regularDrawQueued);
    }

    /**
     * 予約を破棄し、別の描画や分析で置き換えた場合だけ集計する。
     */
    void cancel(const bool fromMerged) {
        if (!this.isPending()) {
            return;
        }

        this.barTime = 0;
        if (fromMerged) {
            DrawWorkload::recordCheck(regularDrawMerged);
        }
    }

    /**
     * 通常描画の予約が残っているか判定する。
     */
    bool isPending() {
        return this.barTime > 0;
    }

    /**
     * 前面復帰時または期限到来時に、現在足と一致する予約だけを取り出す。
     */
    bool take(const bool fromBehind) {
        if (!this.isPending()) {
            return false;
        }

        ulong now = GetTickCount64();
        if (fromBehind && now >= this.queuedAt && now - this.queuedAt < this.delay) {
            return false;
        }

        datetime scheduled = this.barTime;
        this.barTime = 0;
        if (iTime(_Symbol, _Period, 0) != scheduled) {
            DrawWorkload::recordCheck(regularDrawExpired);

            return false;
        }

        if (now >= this.queuedAt) {
            DrawWorkload::recordStatus(regularDrawWaitUs, regularDrawWaitMaxUs, (now - this.queuedAt) * 1000);
        }

        return true;
    }

private:
    /** 判定済みM1足の開始時刻。未予約時は0。 */
    datetime barTime;

    /** 予約時刻（ミリ秒）。 */
    ulong queuedAt;

    /** 通常描画までの待ち時間（ミリ秒）。 */
    ulong delay;
};

#endif // MSTNG_DRAW_REGULAR_WAVE_QUEUE_MQH
