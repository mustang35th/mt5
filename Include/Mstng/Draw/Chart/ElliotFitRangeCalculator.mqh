//+------------------------------------------------------------------+
//|                                     ElliotFitRangeCalculator.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_FIT_RANGE_CALCULATOR_MQH
#define MSTNG_ELLIOT_FIT_RANGE_CALCULATOR_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\DrawProperties.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>

/**
 * 表示範囲内の波動ポイントとラベルの上下余白から固定価格範囲を計算する。
 */
class ElliotFitRangeCalculator {
public:
    /**
     * 現在足で使用する波動ラベルの上位時間足数を取得する。
     *
     * 上位3足が存在しない場合は従来の上位2足レイアウトを維持する。
     *
     * @param fromElliotAll Elliott分析結果
     * @param fromDisplayCount 設定上の上位時間足数
     * @return 描画レイアウトへ使用する上位時間足数
     */
    int getLayoutHigherTimeFrameDisplayCount(
        ElliotAll *fromElliotAll, const int fromDisplayCount
    ) {
        if (fromDisplayCount == 3) {
            Elliot *elliotHigher3 = fromElliotAll.getElliot(
                fromElliotAll.marketContext.timeFrame,
                3
            );

            if (elliotHigher3 != NULL) {
                return 3;
            }
        }

        return 2;
    }

    /**
     * 画面内に描画するElliottポイントを価格範囲へ追加する。
     *
     * @param fromElliotAll Elliott分析結果
     * @param fromRightVisibleBar 右端表示バー
     * @param fromFirstVisibleBar 左端表示バー
     * @param toPriceMin 最安値
     * @param toPriceMax 最高値
     * @param fromHigherTimeFrameDisplayCount 計算対象の上位時間足数
     * @param fromLeftTime 全件取得時の表示左端時刻。0の場合はバー位置で判定
     */
    void addVisibleElliotRange(
            ElliotAll *fromElliotAll,
            int fromRightVisibleBar,
            int fromFirstVisibleBar,
            double &toPriceMin,
            double &toPriceMax,
            int fromHigherTimeFrameDisplayCount,
            const datetime fromLeftTime
    ) {
        for (int i = 0; i <= fromHigherTimeFrameDisplayCount; i++) {
            Elliot *elliot = NULL;

            if (i == 0) {
                elliot = fromElliotAll.getElliot(fromElliotAll.marketContext.timeFrame);
            } else {
                elliot = fromElliotAll.getElliot(fromElliotAll.marketContext.timeFrame, i);
            }

            if (elliot == NULL) {
                continue;
            }

            for (int j = 0; j < elliot.waveList.Total(); j++) {
                Wave *wave = elliot.waveList.At(j);

                if (wave == NULL) {
                    continue;
                }

                for (int k = 1; k < wave.zigZagPointList.Total(); k++) {
                    ZigZagPoint *zigZagPoint = wave.zigZagPointList.At(k);

                    if (zigZagPoint == NULL || zigZagPoint.barTime <= 0) {
                        continue;
                    }

                    if (!MathIsValidNumber(zigZagPoint.rate)
                            || zigZagPoint.rate == EMPTY_VALUE
                            || zigZagPoint.rate <= 0) {
                        continue;
                    }

                    // 範囲を広げない点は、表示中のバーかどうかを調べる必要がない。
                    if (zigZagPoint.rate >= toPriceMin && zigZagPoint.rate <= toPriceMax) {
                        continue;
                    }

                    // 最新足まで全件取得済みなら左端時刻だけで表示範囲を判定できる。
                    if (fromLeftTime > 0 && fromRightVisibleBar == 0) {
                        if (zigZagPoint.barTime < fromLeftTime) {
                            continue;
                        }
                    } else {
                        int barIndex = DrawSyncTiming::barShift(fromElliotAll.marketContext.symbolName,
                            fromElliotAll.marketContext.timeFrame, zigZagPoint.barTime, false);
                        if (barIndex < fromRightVisibleBar || barIndex > fromFirstVisibleBar) {
                            continue;
                        }
                    }

                    toPriceMin = MathMin(toPriceMin, zigZagPoint.rate);
                    toPriceMax = MathMax(toPriceMax, zigZagPoint.rate);
                }
            }
        }
    }

    /**
     * 上位足数とフォント寸法に合わせ、上下にラベル用の余白を加える。
     */
    bool addPadding(const double priceMin, const double priceMax, const int layoutHigherTimeFrameDisplayCount,
            const int fromChartHeight, double &toFixedMin, double &toFixedMax) {
        double fontHeight = (double)this.drawProperties.fontPixelHeight;

        if (fontHeight <= 0) {
            fontHeight = (double)this.drawProperties.elliotFontSize;
        }

        double maxFontHeight = fontHeight
            * (double)(
                this.drawProperties.elliotFontSize
                + layoutHigherTimeFrameDisplayCount * 2
            )
            / (double)this.drawProperties.elliotFontSize;
        double labelDistance = (double)this.drawProperties.elliotPixelDistance;
        double topLevel =
            (double)(layoutHigherTimeFrameDisplayCount + 1);
        double bottomLevel = topLevel * 1.5;

        // DrawElliotの上位3足目に追加した間隔を上下余白へ反映する。
        if (layoutHigherTimeFrameDisplayCount == 3) {
            topLevel += 0.5;
            bottomLevel += 1.5;
        }

        int topPadding = (int)MathCeil(
            (topLevel * (fontHeight + labelDistance))
            + (maxFontHeight / 2.0)
            + labelDistance
        );
        int bottomPadding = (int)MathCeil(
            ((bottomLevel - 1.0) * fontHeight)
            + (bottomLevel * labelDistance)
            + (maxFontHeight / 2.0)
            + labelDistance
        );
        int usableHeight = fromChartHeight - topPadding - bottomPadding;

        if (usableHeight <= 0 || priceMax <= priceMin) {
            return false;
        }

        double pricePerPixel = (priceMax - priceMin) / (double)usableHeight;

        toFixedMax = priceMax + ((double)topPadding * pricePerPixel);
        toFixedMin = priceMin - ((double)bottomPadding * pricePerPixel);

        if (!MathIsValidNumber(toFixedMin) || !MathIsValidNumber(toFixedMax)) {
            return false;
        }

        if (toFixedMax <= toFixedMin) {
            return false;
        }

        return true;
    }

private:
    /** Elliottラベルのフォントおよびピクセル間隔設定。 */
    DrawProperties drawProperties;
};

#endif // MSTNG_ELLIOT_FIT_RANGE_CALCULATOR_MQH
