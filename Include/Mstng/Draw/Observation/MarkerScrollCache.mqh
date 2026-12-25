//+------------------------------------------------------------------+
//|                                            MarkerScrollCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_MARKER_SCROLL_CACHE_MQH
#define MSTNG_MARKER_SCROLL_CACHE_MQH

#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Draw\Observation\MarkerProjection.mqh>
#include <Mstng\Draw\Observation\MarkerScrollVerifier.mqh>

/**
 * 保存マーカーの前回座標を時刻順に退避し、横移動後に利用できる点だけを返す。
 */
class MarkerScrollCache {
public:
    /**
     * 前回の描画条件と退避領域を解放する。
     */
    void clear() {
        this.markerShape = "";
        this.previousCount = 0;
        this.nextIndex = 0;
        ArrayFree(this.previous);
    }

    /**
     * 同じ系列の有効な点だけを保存する。時刻が昇順でなければ再利用しない。
     */
    void capture(const MarkerProjection &fromPoints[], const bool fromReuse, const string fromNextShape = "") {
        this.previousCount = 0;
        this.nextIndex = 0;
        this.shiftX = 0;
        this.unavailable = markerMissTime;
        int count = ArraySize(fromPoints);

        // 価格軸や縮尺が変わる場合は、直後に破棄する座標の退避を省く。
        if (fromReuse && count > 0 && fromNextShape != "" && this.markerShape != fromNextShape) {
            this.unavailable = markerMissShape;
            DrawWorkload::recordMarker(true, false, false);

            return;
        }

        if (!fromReuse || count <= 0 || ArrayResize(this.previous, count) != count) {
            if (count <= 0) {
                this.unavailable = markerMissCold;
            } else if (!fromReuse) {
                this.unavailable = markerMissSeries;
            } else {
                this.unavailable = markerMissStorage;
            }

            DrawWorkload::recordMarker(false, false, false);

            return;
        }

        for (int i = 0; i < count; i++) {
            if (fromPoints[i].barTime <= 0) {
                continue;
            }

            if (this.previousCount > 0 && this.previous[this.previousCount - 1].barTime >= fromPoints[i].barTime) {
                this.previousCount = 0;
                break;
            }

            this.previous[this.previousCount] = fromPoints[i];
            this.previousCount++;
        }
    }

    /**
     * 定期再取得後も時刻と添字が全件一致する配列を3点照合し、横移動分だけ補正する。
     * 照合に失敗した場合は呼出元で全点を無効にする。
     */
    bool align(const long fromChartId, MarkerProjection &fromPoints[]) {
        int count = ArraySize(fromPoints);
        this.previousCount = 0;
        if (!this.verifyShift(fromChartId, fromPoints, count)) {
            return false;
        }

        if (this.shiftX != 0) {
            for (int i = 0; i < count; i++) {
                fromPoints[i].positionX += this.shiftX;
            }
        }

        return true;
    }

    /**
     * 表示条件を確定し、横移動以外の変化や照合失敗時は退避した点を破棄する。
     */
    void validate(const long fromChartId, const string fromShape, const bool fromValid, const bool fromMoved,
        const bool fromAdvanced = false) {
        if (!fromValid || this.markerShape != fromShape) {
            if (this.previousCount > 0) {
                DrawWorkload::recordMarker(true, false, false);
            }

            this.previousCount = 0;
        }

        this.markerShape = fromShape;
        if ((!fromMoved && !fromAdvanced) || this.previousCount == 0) {
            return;
        }

        if (!this.verifyShift(fromChartId, this.previous, this.previousCount)) {
            this.unavailable = markerMissVerify;
            this.previousCount = 0;

            return;
        }

        if (fromAdvanced) {
            DrawWorkload::recordAdvance();
        }
    }

    /**
     * 観測の添字が変わった場合も、足時刻と安値が一致する座標だけを今回の位置に引き継ぐ。
     */
    bool find(const datetime fromTime, const double fromLow, int &fromX, int &fromY,
            MarkerPositionResult &fromResult) {
        if (this.previousCount == 0) {
            fromResult = this.unavailable;

            return false;
        }

        int index = this.nextIndex;
        if (index >= this.previousCount || this.previous[index].barTime != fromTime) {
            index = this.findPreviousIndex(fromTime);
            if (index < 0) {
                fromResult = markerMissTime;

                return false;
            }
        }

        this.nextIndex = index + 1;
        if (this.previous[index].low != fromLow) {
            fromResult = markerMissLow;

            return false;
        }

        fromX = this.previous[index].positionX + this.shiftX;
        fromY = this.previous[index].positionY;

        return true;
    }

private:
    /** 前回の座標をまとめて利用できない理由。 */
    MarkerPositionResult unavailable;

    /** マーカーの描画時に確定した比較用キー。 */
    string markerShape;

    /** 時刻順に詰めた前回のマーカー。波動ラベルのキャッシュでは使わない。 */
    MarkerProjection previous[];

    /** 前回の有効な座標数。 */
    int previousCount;

    /** 時刻順に照合するときの次の候補。 */
    int nextIndex;

    /** 3点で確認した横移動量。 */
    int shiftX;

    /**
     * 直接参照と退避配列で同じ3点を照合し、一様な横移動だけを受け付ける。
     */
    bool verifyShift(const long fromChartId, const MarkerProjection &fromPoints[], const int fromCount) {
        MarkerScrollVerifier verifier;
        if (!verifier.verify(fromChartId, fromPoints, fromCount)) {
            DrawWorkload::recordMarker(true, true, false);

            return false;
        }

        this.shiftX = verifier.getShiftX();

        return true;
    }

    /**
     * 表示範囲の移動や欠測で次の候補が一致しない場合に前回の座標を時刻で検索する。
     */
    int findPreviousIndex(const datetime fromTime) {
        int left = 0;
        int right = this.previousCount - 1;
        while (left <= right) {
            int middle = left + (right - left) / 2;
            if (this.previous[middle].barTime < fromTime) {
                left = middle + 1;
            } else if (this.previous[middle].barTime > fromTime) {
                right = middle - 1;
            } else {
                return middle;
            }
        }

        return -1;
    }
};

#endif // MSTNG_MARKER_SCROLL_CACHE_MQH
