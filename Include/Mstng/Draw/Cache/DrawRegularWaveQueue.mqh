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
const ulong regularWaveSlots = 5;

/** 背面で同じ足を再描画する最小間隔（ミリ秒）。 */
const ulong regularWaveRepeatMs = 22000;

/**
 * 背面M1でタイマーへ移す波動描画の種類。
 */
enum RegularWaveRequest {
    regularWaveNewBar,
    regularWaveSameBar
};

/**
 * 背面の通常M1描画を1件だけ予約する。分析結果への参照は保持しない。
 */
class DrawRegularWaveQueue {
public:
    /**
     * 新規足の判定を終えたチャートごとに次の1～5回目のタイマーへ分散する。
     */
    void schedule(const datetime fromBar) {
        this.reserve(fromBar, GetTickCount64(), regularWaveMinimumMs + this.slotDelay(), regularWaveNewBar);
        DrawWorkload::recordCheck(regularDrawQueued);
    }

    /**
     * 直近の描画成功時から期限を決め、再分析での差し替えによる先送りを防ぐ。
     */
    bool scheduleRepeat(const datetime fromBar) {
        ulong now = GetTickCount64();
        ulong interval = regularWaveRepeatMs + this.slotDelay();
        if (this.lastDraw == 0 || now < this.lastDraw || now - this.lastDraw >= interval) {
            return false;
        }

        this.reserve(fromBar, now, interval - (now - this.lastDraw), regularWaveSameBar);
        DrawWorkload::recordCheck(backgroundRepeatQueued);

        return true;
    }

    /**
     * 未完了の描画は間隔制限の対象にしない。
     */
    void complete(const bool fromComplete) {
        this.lastDraw = 0;
        if (fromComplete) {
            this.lastDraw = GetTickCount64();
        }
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

        if (this.request == regularWaveSameBar) {
            DrawWorkload::recordCheck(backgroundRepeatTaken);
        }

        if (now >= this.queuedAt) {
            DrawWorkload::recordStatus(regularDrawWaitUs, regularDrawWaitMaxUs, (now - this.queuedAt) * 1000);
        }

        return true;
    }

private:
    /** 前回の描画成功時刻（ミリ秒）。 */
    ulong lastDraw;

    /** 予約中の描画の種類。予約の有無は足時刻で判定する。 */
    RegularWaveRequest request;

    /** 判定済みM1足の開始時刻。未予約時は0。 */
    datetime barTime;

    /** 予約時刻（ミリ秒）。 */
    ulong queuedAt;

    /** 通常描画までの待ち時間（ミリ秒）。 */
    ulong delay;

    /**
     * 端末・チャートごとに割り当てた分散時間を返す。
     */
    ulong slotDelay() const {
        return (DrawSyncPolicy::getDisplayShift() % regularWaveSlots) * regularWaveStepMs;
    }

    /**
     * 描画期限の起点と待機時間を足ごとに一件だけ保持する。
     */
    void reserve(const datetime fromBar, const ulong fromNow, const ulong fromDelay, const RegularWaveRequest fromRequest) {
        this.request = fromRequest;
        this.barTime = fromBar;
        this.queuedAt = fromNow;
        this.delay = fromDelay;
    }
};

#endif // MSTNG_DRAW_REGULAR_WAVE_QUEUE_MQH
