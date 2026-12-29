//+------------------------------------------------------------------+
//|                                   ElliotLabelCoordinateCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_LABEL_COORDINATE_CACHE_MQH
#define MSTNG_DRAW_ELLIOT_LABEL_COORDINATE_CACHE_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Wave\Label\ElliotLabelProjection.mqh>
#include <Mstng\Draw\Wave\Label\ElliotLabelViewKeyCache.mqh>
#include <Mstng\Draw\Wave\WaveDrawTiming.mqh>

/**
 * 波動ラベルの基準点を保持し、価格系列と表示条件が同じときに座標を再利用する。
 */
class ElliotLabelCoordinateCache {
public:
    /**
     * 価格軸だけが変わった場合に前回の横座標を返す。
     */
    int retainedX(const datetime fromTime) {
        if (this.retainHorizontal) {
            int slot = (int)((fromTime ^ (fromTime >> 9)) % 512);
            if (this.xTimes[slot] == fromTime) {
                return this.xValues[slot];
            }
        }

        return -1;
    }

    /**
     * キャッシュを解放し、次の準備まで直接変換に戻す。
     */
    void clear() {
        this.view.invalidateView();
        this.retainHorizontal = false;
        this.previousHorizontal = "";
        this.viewKey = "";
        this.pendingLabelKey = "";
        ArrayFree(this.points);
    }

    /**
     * 同じ系列・表示条件なら追加した領域だけ初期化し、既存点は取得時に時刻と安値を照合する。
     * 表示条件の取得や領域の確保に失敗しても、呼出元は通常の変換を続けられる。
     */
    void prepare(const long fromChartId, const int fromWidth, const int fromHeight,
            const int fromCount, const bool fromSeriesReused) {
        string key = this.view.getViewKey(fromChartId, fromWidth, fromHeight);
        // 波動ラベルの取得失敗中は点を読み書きせず、同じ系列の直前1回分だけ照合用に残す。
        if (key == "" && this.viewKey != "" && fromSeriesReused && fromCount == ArraySize(this.points)) {
            this.pendingLabelKey = this.viewKey;
            this.viewKey = "";

            return;
        }

        if (this.pendingLabelKey != "") {
            if (key == this.pendingLabelKey && fromSeriesReused && fromCount == ArraySize(this.points)) {
                this.viewKey = key;
                DrawWorkload::recordCheck(viewLabelResumed);
            }

            this.pendingLabelKey = "";
        }

        this.preparePoints(key, fromCount, fromSeriesReused);
    }

    /**
     * 新規足で左右端と内部の3点を実測する。横移動だけで一致した範囲の既存点を引き継ぐ。
     * @return 一致しない場合は変更せずfalseを返し、呼出元で全点を破棄する。
     */
    bool shiftBar(const int fromWidth, const int fromHeight, const datetime fromPrevious, WaveDrawTiming *fromTiming) {
        string key = this.view.getViewKey(0, fromWidth, fromHeight);
        if (key == "" || this.viewKey == "") {
            return false;
        }

        // 過去へスクロール中は新規足で先頭バー番号だけが1増え、各時刻のXは変わらない。
        bool stationary = key != this.viewKey;
        if (stationary && this.viewKey != this.view.getShape() + StringFormat("/%I64d", this.view.firstBar() - 1)) {
            return false;
        }

        int left = -1;
        int right = -1;
        int count = 0;
        int size = ArraySize(this.points);
        for (int i = 0; i < size; i++) {
            if (this.points[i].barTime <= 0 || this.points[i].barTime > fromPrevious
                    || this.points[i].positionX < 0 || this.points[i].positionX >= fromWidth
                    || this.points[i].positionY < 0 || this.points[i].positionY >= fromHeight) {
                continue;
            }

            count++;
            if (left < 0 || this.points[i].positionX < this.points[left].positionX) {
                left = i;
            }

            if (right < 0 || this.points[i].positionX > this.points[right].positionX) {
                right = i;
            }
        }

        if (count < 6 || left == right) {
            if (fromTiming != NULL) {
                fromTiming.labelCache.shiftRejected = 1;
            }

            return false;
        }

        int low = this.points[left].positionX;
        int high = this.points[right].positionX;
        int middle = -1;
        for (int i = 0; i < size; i++) {
            if (this.points[i].barTime > 0 && this.points[i].barTime <= fromPrevious
                    && this.points[i].positionX > low && this.points[i].positionX < high
                    && this.points[i].positionY >= 0 && this.points[i].positionY < fromHeight) {
                middle = i;
                break;
            }
        }

        if (middle < 0) {
            if (fromTiming != NULL) {
                fromTiming.labelCache.shiftRejected = 1;
            }

            return false;
        }

        int delta = 0;
        int index = left;
        for (int i = 0; i < 3; i++) {
            int actualX = 0;
            int actualY = 0;
            ulong started = WaveDrawTiming::startConversion(fromTiming);
            bool ok = DrawSyncTiming::project(0, 0, this.points[index].barTime, this.points[index].low, actualX, actualY);
            WaveDrawTiming::finishConversion(fromTiming, started, false);
            if (!ok || actualY != this.points[index].positionY || actualX > this.points[index].positionX
                    || (stationary && actualX != this.points[index].positionX)
                    || (i > 0 && actualX - this.points[index].positionX != delta)) {
                if (fromTiming != NULL) {
                    if (!ok) {
                        fromTiming.labelCache.shiftRejected = 2;
                    } else if (actualY != this.points[index].positionY) {
                        fromTiming.labelCache.shiftRejected = 3;
                    } else {
                        fromTiming.labelCache.shiftRejected = 4;
                    }
                }

                return false;
            }

            delta = actualX - this.points[index].positionX;
            index = right;
            if (i == 1) {
                index = middle;
            }
        }

        int retained = 0;
        for (int i = 0; i < size; i++) {
            if (this.points[i].barTime <= 0 || this.points[i].barTime > fromPrevious
                    || this.points[i].positionX < low || this.points[i].positionX > high
                    || this.points[i].positionX + delta < 0 || this.points[i].positionY < 0
                    || this.points[i].positionY >= fromHeight) {
                this.points[i].barTime = 0;
                continue;
            }

            this.points[i].positionX += delta;
            retained++;
        }

        this.viewKey = key;
        if (fromTiming != NULL) {
            fromTiming.labelCache.shiftedPoints += retained;
        }

        return true;
    }

    /**
     * 待機中も上下限を再読込し、回復・表示変更・API失敗は即時描画へ戻す。
     */
    bool stillInvalid(const int fromWidth, const int fromHeight, const string fromKey) {
        return fromKey != "" && this.view.getViewKey(0, fromWidth, fromHeight) == ""
            && this.invalidPriceRange() == fromKey;
    }

    /**
     * 直近の表示範囲取得で上下限が不正だった場合の条件を返す。
     */
    string invalidPriceRange() const { return this.view.getInvalidRangeKey(); }

    /**
     * 基準点の照合に使った表示条件を返す。取得失敗時は空文字列。
     */
    string getProjectionKey() const { return this.viewKey; }

    /**
     * 前回の描画以降、拡大率・価格軸・表示位置・画面サイズが同じか確認する。
     */
    bool matchesView(const long fromChartId, const int fromWidth, const int fromHeight) {
        return this.viewKey != "" && this.viewKey == this.view.getViewKey(fromChartId, fromWidth, fromHeight);
    }

    /**
     * 直近の表示条件キーに含まれる先頭足番号を返す。無効時は-1。
     */
    long getFirstVisibleBar() const {
        if (this.viewKey == "") {
            return -1;
        }

        return this.view.firstBar();
    }

    /**
     * 今回の表示条件の照合に使用したメインチャートの価格範囲を返す。
     */
    bool getPriceRange(double &fromMinimum, double &fromMaximum) {
        if (this.viewKey == "") {
            return false;
        }

        fromMinimum = this.view.minimumPrice();
        fromMaximum = this.view.maximumPrice();

        return true;
    }

    /**
     * 波動ラベルの照合用に、基準点の時刻を返す。未取得・無効化済みは0。
     */
    datetime getBarTime(const int fromIndex) const {
        if (this.viewKey == "" || fromIndex < 0 || fromIndex >= ArraySize(this.points)) {
            return 0;
        }

        return this.points[fromIndex].barTime;
    }

    /**
     * 同じ添字・時刻・安値の座標だけを返す。
     */
    bool get(const int fromIndex, const datetime fromTime, const double fromLow,
            int &fromX, int &fromY) {
        if (this.viewKey == "" || fromIndex < 0 || fromIndex >= ArraySize(this.points) || fromTime <= 0
                || this.points[fromIndex].barTime != fromTime || this.points[fromIndex].low != fromLow) {
            return false;
        }

        fromX = this.points[fromIndex].positionX;
        fromY = this.points[fromIndex].positionY;

        return true;
    }

    /**
     * 画面外も含め、成功した座標変換だけを保存する。
     */
    void store(const int fromIndex, const datetime fromTime, const double fromLow,
            const int fromX, const int fromY) {
        if (this.viewKey == "" || fromIndex < 0 || fromIndex >= ArraySize(this.points)) {
            return;
        }

        this.points[fromIndex].barTime = fromTime;
        this.points[fromIndex].low = fromLow;
        this.points[fromIndex].positionX = fromX;
        this.points[fromIndex].positionY = fromY;
    }

private:
    /** 表示条件が一時的に取得できなかった波動ラベルの直前のキー。 */
    string pendingLabelKey;

    /** 表示範囲の取得結果。 */
    ElliotLabelViewKeyCache view;

    /** 前回の表示条件。 */
    string viewKey;

    /** 前回の横軸条件 */
    string previousHorizontal;

    /** 価格軸変更前の横座標が参照可能か */
    bool retainHorizontal;

    /** 横座標を保持する時刻 */
    datetime xTimes[512];

    /** 時刻ごとの横座標 */
    int xValues[512];

    /** 波動ラベルの添字に対応する変換結果。 */
    ElliotLabelProjection points[];

    /**
     * 取得済みの表示条件で座標領域を準備する。
     */
    void preparePoints(const string fromKey, const int fromCount, const bool fromSeriesReused) {
        int previousSize = ArraySize(this.points);
        if (fromKey == "" || fromCount <= 0 || ArrayResize(this.points, fromCount) != fromCount) {
            this.clear();

            return;
        }

        this.retainHorizontal = false;
        if (fromSeriesReused && previousSize == fromCount && this.viewKey != "" && this.viewKey != fromKey
                && this.previousHorizontal == this.view.horizontalKey()) {
            this.retainHorizontal = true;
            ArrayInitialize(this.xTimes, 0);
            for (int i = 0; i < previousSize; i++) {
                if (this.points[i].barTime > 0 && this.points[i].positionX >= 0) {
                    datetime stamp = this.points[i].barTime;
                    int slot = (int)((stamp ^ (stamp >> 9)) % 512);
                    this.xTimes[slot] = stamp;
                    this.xValues[slot] = this.points[i].positionX;
                }
            }
        }

        this.previousHorizontal = this.view.horizontalKey();
        int first = 0;
        if (fromSeriesReused && this.viewKey == fromKey) {
            first = previousSize;
        }

        for (int i = first; i < fromCount; i++) {
            this.points[i].barTime = 0;
        }

        this.viewKey = fromKey;
    }
};

#endif // MSTNG_DRAW_ELLIOT_LABEL_COORDINATE_CACHE_MQH
