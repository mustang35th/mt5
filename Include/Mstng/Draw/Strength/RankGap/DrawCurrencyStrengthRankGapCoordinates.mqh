//+------------------------------------------------------------------+
//|                       DrawCurrencyStrengthRankGapCoordinates.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_CURRENCY_STRENGTH_RANK_GAP_COORDINATES_MQH
#define MSTNG_DRAW_CURRENCY_STRENGTH_RANK_GAP_COORDINATES_MQH

#include <Mstng\Draw\Strength\RankGap\CurrencyStrengthRankGapViewport.mqh>

/**
 * 塗りと文字との重なり判定に共用する、可視範囲とその隣の折れ線頂点。
 */
struct CurrencyStrengthRankGapLinePoint {
    /** 順位差と画面座標が有効な場合true。 */
    bool valid;

    /** この頂点のチャート足時刻。 */
    datetime time;

    /** チャート内の横座標。画面外の端点も保持する。 */
    int left;

    /** サブ画面内の縦座標。 */
    int top;
};

/**
 * 1回の描画処理内で、同じ画面・バッファ範囲の座標変換を共有する。
 * 呼出側は描画処理の開始時にbeginFrameを呼び、データ更新を持ち越さない。
 */
class DrawCurrencyStrengthRankGapCoordinates {
public:
    /** prepareで指定した開始添字から古い足へ並ぶ頂点。ready後だけ参照する。 */
    CurrencyStrengthRankGapLinePoint points[];

    /** 今回の描画だけで共有するチャート表示範囲。 */
    CurrencyStrengthRankGapViewport viewport;

    /**
     * 未取得状態で初期化する。
     */
    DrawCurrencyStrengthRankGapCoordinates() {
        this.beginFrame();
    }

    /**
     * 新しい描画処理を開始する。配列領域を保持し、座標の有効性だけを解除する。
     */
    void beginFrame() {
        this.viewport.reset();
        this.ready = false;
        this.zeroReady = false;
    }

    /**
     * 保持する座標配列も解放する。
     */
    void clear() {
        this.beginFrame();
        ArrayFree(this.points);
    }

    /**
     * 有効な足を一度だけ座標化する。画面・範囲が同じなら今回の結果を共有する。
     * 欠損は無効な頂点として残し、座標変換失敗は共有せず次回再試行する。
     */
    bool prepare(const long fromChartId, const int fromSubWindow, const string fromViewKey,
            const double &fromGap[], const double &fromBarTime[],
            const int fromNewest, const int fromOldest, const int fromOffset) {
        if (this.ready && this.chartId == fromChartId && this.subWindow == fromSubWindow
                && this.viewKey == fromViewKey && this.newest == fromNewest
                && this.oldest == fromOldest && this.offset == fromOffset) {
            return true;
        }

        this.ready = false;
        this.zeroReady = false;
        int count = MathMax(0, fromOldest - fromNewest + 1);
        if (fromNewest < 0 || fromOldest >= MathMin(ArraySize(fromGap), ArraySize(fromBarTime))
                || ArrayResize(this.points, count) != count) {
            return false;
        }

        this.chartId = fromChartId;
        this.subWindow = fromSubWindow;
        this.viewKey = fromViewKey;
        this.newest = fromNewest;
        this.oldest = fromOldest;
        this.offset = fromOffset;
        for (int i = 0; i < count; i++) {
            ZeroMemory(this.points[i]);
            int index = fromNewest + i;
            if (fromGap[index] == EMPTY_VALUE || !MathIsValidNumber(fromGap[index])
                    || !MathIsValidNumber(fromBarTime[index]) || fromBarTime[index] <= 0) {
                continue;
            }

            int left = 0;
            int top = 0;
            datetime barTime = (datetime)fromBarTime[index];
            if (!ChartTimePriceToXY(fromChartId, fromSubWindow, barTime, fromGap[index], left, top)) {
                return false;
            }

            this.points[i].valid = true;
            this.points[i].time = barTime;
            this.points[i].left = left;
            this.points[i].top = top - fromOffset;
        }

        this.ready = true;

        return true;
    }

    /**
     * 同じ描画処理の0ライン座標を必要になった時点で一度だけ取得する。
     */
    bool getZeroY(const datetime fromTime, int &toZeroY) {
        if (!this.ready) {
            return false;
        }

        if (!this.zeroReady) {
            int ignoredX = 0;
            int top = 0;
            if (!ChartTimePriceToXY(this.chartId, this.subWindow, fromTime, 0.0, ignoredX, top)) {
                return false;
            }

            this.zeroY = top - this.offset;
            this.zeroReady = true;
        }

        toZeroY = this.zeroY;

        return true;
    }

private:
    /** 今回の頂点変換が完了した場合true。 */
    bool ready;

    /** 0ラインを変換済みの場合true。 */
    bool zeroReady;

    /** 変換対象チャート。 */
    long chartId;

    /** 変換対象サブウィンドウ。 */
    int subWindow;

    /** 画面構成とバッファ件数の識別子。 */
    string viewKey;

    /** 元バッファの開始添字。 */
    int newest;

    /** 元バッファの終了添字。 */
    int oldest;

    /** サブウィンドウ上端の座標。 */
    int offset;

    /** サブウィンドウ内の0ライン座標。 */
    int zeroY;
};

#endif
