//+------------------------------------------------------------------+
//|                                        ElliotLabelPriceScale.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_LABEL_PRICE_SCALE_MQH
#define MSTNG_DRAW_ELLIOT_LABEL_PRICE_SCALE_MQH

#include <Mstng\Draw\MarkerPositionCache.mqh>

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
    }

    /**
     * 描画ごとに照合をやり直す。位置計算用に取得済みの価格範囲だけを使う。
     */
    void preparePriceScale(MarkerPositionCache &fromPoints, const int fromHeight) {
        this.chartHeight = fromHeight;
        this.disable();
        double minimum = 0.0;
        double maximum = 0.0;
        if (_Digits > 8 || _Point <= 0.0 || !fromPoints.getPriceRange(minimum, maximum)
                || !MathIsValidNumber(minimum) || !MathIsValidNumber(maximum) || maximum <= minimum) {
            return;
        }

        // 上端を0、下限価格を高さとした換算式を、この描画の実測値で照合する。
        this.topPrice = maximum;
        this.rowStep = (maximum - minimum) / this.chartHeight;
        this.firstRow = this.chartHeight;
        this.lastRow = -1;
        this.scaleMatches = 0;
    }

    /**
     * 通常の逆変換結果で照合する。1行でも不一致ならその描画中はMT5を使う。
     */
    void verifyRowPrice(const int fromRow, const double fromPrice) {
        if (this.scaleMatches < 0) {
            return;
        }

        double expected = NormalizeDouble(this.topPrice - fromRow * this.rowStep, _Digits);
        if (expected != fromPrice) {
            this.disable();
            return;
        }

        // 行キャッシュの衝突で同じ端点を再取得しても、3行目には数えない。
        if (fromRow == this.firstRow || fromRow == this.lastRow) {
            return;
        }

        this.firstRow = MathMin(this.firstRow, fromRow);
        this.lastRow = MathMax(this.lastRow, fromRow);
        this.scaleMatches++;
    }

    /**
     * 高さの4分の1以上にまたがる3行以上で一致した場合だけ上下FIT前の価格を計算する。
     * 丸めの境界では演算順による1ポイントの差を避けるためMT5へ戻す。
     */
    bool calculateRowPrice(const int fromRow, double &fromPrice) {
        if (this.scaleMatches < 3 || fromRow < this.firstRow || fromRow > this.lastRow
                || (this.lastRow - this.firstRow) * 4 < this.chartHeight) {
            return false;
        }

        double price = this.topPrice - fromRow * this.rowStep;
        double rounded = NormalizeDouble(price, _Digits);
        if (MathAbs(price - rounded) >= _Point * 0.499999) {
            return false;
        }

        fromPrice = rounded;

        return true;
    }

private:
    /** 描画開始時のメインチャート高さ。 */
    int chartHeight;

    /** 今回の描画で換算価格がMT5と一致した行数。-1は計算を無効にする。 */
    int scaleMatches;

    /** 照合した最上行。 */
    int firstRow;

    /** 照合した最下行。 */
    int lastRow;

    /** 表示価格の上限。 */
    double topPrice;

    /** メイン窓の1ピクセル分の価格。 */
    double rowStep;
};

#endif // MSTNG_DRAW_ELLIOT_LABEL_PRICE_SCALE_MQH
