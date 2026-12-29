//+------------------------------------------------------------------+
//|                                        ElliotLabelPriceScale.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_LABEL_PRICE_SCALE_MQH
#define MSTNG_DRAW_ELLIOT_LABEL_PRICE_SCALE_MQH

#include <Mstng\Draw\Wave\Label\ElliotLabelCoordinateCache.mqh>
#include <Mstng\Draw\Wave\WaveDrawTiming.mqh>

/**
 * MT5の逆変換結果と照合できた範囲だけ、縦座標から価格を計算する。
 */
class ElliotLabelPriceScale {
public:
    /**
     * 次の描画まで計算を無効にする。
     */
    void disable() {
        this.scaleMatches = -1;
        this.measuredOnly = false;
    }

    /**
     * 実測で異なる3行以上が一致している場合だけ前回の同じ行を参照できる。
     * 未取得行の補間には別途、照合範囲の条件も適用する。
     */
    bool hasVerifiedRows() const { return this.scaleMatches >= 3; }

    /**
     * 補間不可でも、前回実測した同じ行との照合が可能な状態か。
     */
    bool canCheckMeasured() const { return this.measuredOnly; }

    /**
     * 描画ごとに照合をやり直す。位置計算用に取得済みの価格範囲だけを使う。
     *
     * @return 前回の照合が有効で、高さと価格の上下限も同じ場合true
     */
    bool preparePriceScale(ElliotLabelCoordinateCache &fromPoints, const int fromHeight) {
        double minimum = 0.0;
        double maximum = 0.0;
        if (_Digits > 8 || _Point <= 0.0 || !fromPoints.getPriceRange(minimum, maximum)
                || !MathIsValidNumber(minimum) || !MathIsValidNumber(maximum) || maximum <= minimum) {
            this.disable();

            return false;
        }

        bool sameScale = (this.hasVerifiedRows() || this.measuredOnly) && this.chartHeight == fromHeight
            && this.bottomPrice == minimum && this.topPrice == maximum;

        // 上端を0、下限価格を高さとした換算式を、この描画の実測値で照合する。
        this.chartHeight = fromHeight;
        this.bottomPrice = minimum;
        this.topPrice = maximum;
        this.rowStep = (maximum - minimum) / this.chartHeight;
        this.sampleCount = 0;
        this.firstRow = this.chartHeight;
        this.lastRow = -1;
        this.scaleMatches = 0;
        this.measuredOnly = false;

        return sameScale;
    }

    /**
     * 通常の逆変換結果で照合する。1行でも不一致ならその描画中はMT5を使う。
     */
    void verifyRowPrice(const int fromRow, const double fromPrice, WaveDrawTiming *fromTiming = NULL) {
        if (this.scaleMatches < 0) {
            if (this.measuredOnly) {
                this.sampleRow(fromRow, fromPrice);
            }

            return;
        }

        double expected = NormalizeDouble(this.topPrice - fromRow * this.rowStep, _Digits);
        if (expected != fromPrice) {
            if (fromTiming != NULL) {
                fromTiming.labelCache.mismatch++;
                fromTiming.labelCache.mismatchRow = fromRow;
                fromTiming.labelCache.mismatchMilliPoints = (int)((fromPrice - expected) * 1000.0 / _Point);
                fromTiming.labelCache.mismatchMilliPixels = (int)((fromPrice - (this.topPrice - fromRow * this.rowStep))
                    * 1000.0 / this.rowStep);
            }

            this.scaleMatches = -1;
            this.measuredOnly = true;
            this.sampleRow(fromRow, fromPrice);
            if (fromTiming != NULL && MathAbs(fromPrice - expected) >= this.rowStep) {
                fromTiming.labelCache.scaleDrift++;
            }

            return;
        }

        // 行キャッシュの衝突で同じ端点を再取得しても、3行目には数えない。
        if (fromRow == this.firstRow || fromRow == this.lastRow) {
            return;
        }

        this.includeVerifiedRow(fromRow);
        this.scaleMatches++;
    }

    /**
     * 同じ価格範囲で照合済みの実測行を補間の端点に含める。
     * 前回から引き継いだ行は、今回必要な3行の照合数には加算しない。
     */
    void includeVerifiedRow(const int fromRow) {
        this.firstRow = MathMin(this.firstRow, fromRow);
        this.lastRow = MathMax(this.lastRow, fromRow);
    }

    /**
     * 高さの4分の1以上にまたがる3行以上で一致した場合だけ上下FIT前の価格を計算する。
     * 丸めの境界では演算順による1ポイントの差を避けるためMT5へ戻す。
     */
    bool calculateRowPrice(const int fromRow, double &fromPrice, WaveDrawTiming *fromTiming = NULL) {
        if (this.measuredOnly && this.sampleCount >= 4 && this.interpolateMeasured(fromRow, fromPrice)) {
            if (fromTiming != NULL) {
                fromTiming.labelCache.measuredHits++;
            }

            return true;
        }

        if (this.scaleMatches < 3 || fromRow < this.firstRow || fromRow > this.lastRow
                || (this.lastRow - this.firstRow) * 4 < this.chartHeight) {
            if (fromTiming != NULL) {
                if (this.scaleMatches < 0) {
                    fromTiming.labelCache.disabled++;
                } else {
                    fromTiming.labelCache.sample++;
                }
            }

            return false;
        }

        double price = this.topPrice - fromRow * this.rowStep;
        double rounded = NormalizeDouble(price, _Digits);
        if (MathAbs(price - rounded) >= _Point * 0.499999) {
            if (fromTiming != NULL) {
                fromTiming.labelCache.rounding++;
            }

            return false;
        }

        fromPrice = rounded;

        return true;
    }

private:
    /** 同一描画内で価格軸の不一致後に取得した行数。 */
    int sampleCount;

    /** 照合用の実測行。 */
    int sampleRows[8];

    /** 実測行に対応する価格。 */
    double samplePrices[8];

    /** 描画開始時のメインチャート高さ。 */
    int chartHeight;

    /** 今回の描画で新たに換算価格がMT5と一致した行数。-1は計算を無効にする。 */
    int scaleMatches;

    /** 計算式が一致しないときも同一縮尺の実測値だけは再照合可能。 */
    bool measuredOnly;

    /** 照合した最上行。 */
    int firstRow;

    /** 照合した最下行。 */
    int lastRow;

    /** 表示価格の下限。 */
    double bottomPrice;

    /** 表示価格の上限。 */
    double topPrice;

    /** メイン窓の1ピクセル分の価格。 */
    double rowStep;

    /**
     * 標本は同じ描画内に限定する。行の上下関係と価格が矛盾した場合は実測に戻す。
     */
    void sampleRow(const int fromRow, const double fromPrice) {
        for (int i = 0; i < this.sampleCount; i++) {
            if (this.sampleRows[i] == fromRow) {
                if (this.samplePrices[i] != fromPrice) {
                    this.disable();
                }

                return;
            }

            if ((fromRow - this.sampleRows[i]) * (fromPrice - this.samplePrices[i]) > 0) {
                this.disable();

                return;
            }
        }

        if (this.sampleCount < 8) {
            this.sampleRows[this.sampleCount] = fromRow;
            this.samplePrices[this.sampleCount] = fromPrice;
            this.sampleCount++;
        }
    }

    /**
     * 同じ直線上の実測値に最大半ポイントの丸め誤差を見込む。
     * 複数の行ペアで挟まれ、許容区間の両端が同じ価格に丸まる場合のみ採用する。
     */
    bool interpolateMeasured(const int fromRow, double &fromPrice) {
        double lower = 0.0;
        double upper = 0.0;
        int pairs = 0;
        double margin = _Point * 0.500001;
        for (int i = 0; i < this.sampleCount; i++) {
            for (int j = i + 1; j < this.sampleCount; j++) {
                int span = this.sampleRows[j] - this.sampleRows[i];
                if (MathAbs(span) * 4 < this.chartHeight) {
                    continue;
                }

                double ratio = (double)(fromRow - this.sampleRows[i]) / span;
                if (ratio <= 0.0 || ratio >= 1.0) {
                    continue;
                }

                double price = this.samplePrices[i] + ratio * (this.samplePrices[j] - this.samplePrices[i]);
                if (pairs == 0 || lower < price - margin) {
                    lower = price - margin;
                }

                if (pairs == 0 || upper > price + margin) {
                    upper = price + margin;
                }

                if (lower > upper) {
                    this.disable();

                    return false;
                }

                pairs++;
            }
        }

        if (pairs < 2 || NormalizeDouble(lower, _Digits) != NormalizeDouble(upper, _Digits)) {
            return false;
        }

        fromPrice = NormalizeDouble(lower, _Digits);

        return true;
    }
};

#endif // MSTNG_DRAW_ELLIOT_LABEL_PRICE_SCALE_MQH
