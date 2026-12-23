//+------------------------------------------------------------------+
//|                                          ElliotFitChartRange.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_FIT_CHART_RANGE_MQH
#define MSTNG_ELLIOT_FIT_CHART_RANGE_MQH

/**
 * CopyRatesの上限を超えた表示区間だけ、自チャートのOnCalculateから価格範囲を受け取る。
 * 配列は保持せず、同じインジケーターの上下FITが要求した区間の高安だけを残す。
 */
class ElliotFitChartRange {
public:
    /**
     * 通常の価格取得に戻ったら過去区間の集計を停止する。
     */
    static void clear() {
        leftShift = -1;
        ready = false;
    }

    /**
     * 表示範囲を要求済みで、OnCalculateの価格がまだ揃っていない場合true。
     */
    static bool isPending() {
        return leftShift >= 0 && !ready;
    }

    /**
     * 表示位置が変わった場合は次回のOnCalculateを待ち、別区間の価格は返さない。
     */
    static bool request(const int fromRight, const int fromLeft, double &toMin, double &toMax) {
        if (leftShift != fromLeft || rightShift != fromRight) {
            leftShift = fromLeft;
            rightShift = fromRight;
            ready = false;
        }

        if (!ready) {
            return false;
        }

        toMin = rangeMin;
        toMax = rangeMax;

        return true;
    }

    /**
     * 確定足だけの区間は新規足、履歴再計算、表示位置変更のときだけ集計する。
     * ロード中や価格欠損時は範囲を部分適用せず、既存の価格軸を維持する。
     */
    static void capture(const int fromTotal, const int fromPrevious, const datetime fromBarTime,
            const double &fromHigh[], const double &fromLow[]) {
        if (leftShift < 0) {
            return;
        }

        if (ready && rightShift > 0 && fromPrevious == fromTotal && fromTotal == capturedTotal
                && fromBarTime == capturedBar) {
            return;
        }

        ready = false;
        if (rightShift < 0 || rightShift > leftShift || leftShift >= fromTotal || fromBarTime <= 0
                || ArraySize(fromHigh) != fromTotal || ArraySize(fromLow) != fromTotal) {
            return;
        }

        bool highSeries = ArrayGetAsSeries(fromHigh);
        bool lowSeries = ArrayGetAsSeries(fromLow);
        double minimum = EMPTY_VALUE;
        double maximum = 0.0;
        for (int i = rightShift; i <= leftShift; i++) {
            int highIndex = i;
            int lowIndex = i;
            if (!highSeries) {
                highIndex = fromTotal - 1 - i;
            }
            if (!lowSeries) {
                lowIndex = fromTotal - 1 - i;
            }

            double high = fromHigh[highIndex];
            double low = fromLow[lowIndex];
            if (!MathIsValidNumber(high) || !MathIsValidNumber(low) || high == EMPTY_VALUE
                    || low <= 0 || high < low) {
                return;
            }

            minimum = MathMin(minimum, low);
            maximum = MathMax(maximum, high);
        }

        rangeMin = minimum;
        rangeMax = maximum;
        capturedBar = fromBarTime;
        capturedTotal = fromTotal;
        ready = true;
    }

private:
    /** 要求中の左端。未要求は-1。 */
    static int leftShift;

    /** 要求中の右端。 */
    static int rightShift;

    /** 要求区間を欠損なく集計できた場合true。 */
    static bool ready;

    /** 集計時の最新足の時刻。 */
    static datetime capturedBar;

    /** 集計時のチャート本数。 */
    static int capturedTotal;

    /** 表示区間の最安値。 */
    static double rangeMin;

    /** 表示区間の最高値。 */
    static double rangeMax;
};

int ElliotFitChartRange::leftShift = -1;
int ElliotFitChartRange::rightShift = 0;
bool ElliotFitChartRange::ready = false;
datetime ElliotFitChartRange::capturedBar = 0;
int ElliotFitChartRange::capturedTotal = 0;
double ElliotFitChartRange::rangeMin = 0;
double ElliotFitChartRange::rangeMax = 0;

#endif // MSTNG_ELLIOT_FIT_CHART_RANGE_MQH
