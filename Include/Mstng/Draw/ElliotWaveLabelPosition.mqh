//+------------------------------------------------------------------+
//|                                      ElliotWaveLabelPosition.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_WAVE_LABEL_POSITION_MQH
#define MSTNG_DRAW_ELLIOT_WAVE_LABEL_POSITION_MQH

#include <Mstng\Draw\DrawChartTextBounds.mqh>
#include <Mstng\Draw\DrawProperties.mqh>

/**
 * 共有の座標情報を使い、波動ラベルの上下位置と端の表示レーンを計算する。
 */
class ElliotWaveLabelPosition {
public:
    /**
     * 波動ラベル表示のための価格位置を算出する。
     *
     * チャート座標へ変換できない場合は、表示価格幅から1ピクセル当たりの
     * 価格を算出して同じ上下オフセットを適用する。
     *
     * @param fromTime 基準時間
     * @param fromPrice 基準価格
     * @param fromLevel レベルオフセット
     * @param fromFontSize 文字サイズ
     * @param fromEdgeLane 上下端で使用する表示レーン
     * @param fromContext 同一時間足の描画中だけ共用する画面情報
     * @param fromDrawProperties 基準フォントとラベルの間隔
     * @param fromClampVertical 上下端へ収める場合true
     * @param fromHigherCount レーン間隔を決める上位時間足数
     * @return 調整後価格
     */
    static double getDrawPrice(
        const datetime fromTime,
        const double fromPrice,
        const double fromLevel,
        const int fromFontSize,
        const int fromEdgeLane,
        DrawChartTextContext &fromContext,
        const DrawProperties &fromDrawProperties,
        const bool fromClampVertical,
        const int fromHigherCount
    ) {
        int xPosition = 0;
        int yPosition = 0;
        double convertedPrice = 0;
        double drawPrice = fromPrice;

        double distance = 0;
        if (fromLevel < 0) {
            distance = fromLevel * (double)fromDrawProperties.fontPixelHeight + fromLevel * fromDrawProperties.elliotPixelDistance;
        } else {
            distance = (fromLevel - 1) * (double)fromDrawProperties.fontPixelHeight + fromLevel * fromDrawProperties.elliotPixelDistance;
        }

        int pixelDistance = (int)distance;
        bool isConverted = false;

        if (fromContext.loadPoint(fromTime, fromPrice, xPosition, yPosition)) {
            if (fromContext.loadOffsetPrice(pixelDistance, convertedPrice)) {
                drawPrice = convertedPrice;
                isConverted = true;
            }
        }

        if (!isConverted && fromContext.loadPriceRange()) {
            double pricePerPixel =
                (fromContext.priceMax - fromContext.priceMin) / ((double)fromContext.chartHeight - 1.0);
            drawPrice = fromPrice - (double)pixelDistance * pricePerPixel;
        }

        if (fromClampVertical) {
            return clampDrawPrice(drawPrice, fromFontSize, fromEdgeLane, fromContext,
                fromDrawProperties, fromHigherCount);
        }

        return drawPrice;
    }

private:
    /**
     * ラベル中心価格をチャート上下端の表示レーン内へ収める。
     *
     * @param fromPrice 補正前価格
     * @param fromFontSize 文字サイズ
     * @param fromEdgeLane 上下端で使用する表示レーン
     * @param fromContext 同一時間足の描画中だけ共用する画面情報
     * @param fromDrawProperties 基準フォントとラベルの間隔
     * @param fromHigherCount レーン間隔を決める上位時間足数
     * @return 上下端へ収めた価格
     */
    static double clampDrawPrice(
        const double fromPrice,
        const int fromFontSize,
        const int fromEdgeLane,
        DrawChartTextContext &fromContext,
        const DrawProperties &fromDrawProperties,
        const int fromHigherCount
    ) {
        if (!fromContext.loadPriceRange()) {
            return fromPrice;
        }

        int chartHeight = (int)fromContext.chartHeight;
        double priceMin = fromContext.priceMin;
        double priceMax = fromContext.priceMax;

        int baseFontSize = fromDrawProperties.elliotFontSize;

        if (baseFontSize <= 0) {
            return fromPrice;
        }

        double baseFontHeight = (double)fromDrawProperties.fontPixelHeight;

        if (baseFontHeight <= 0) {
            baseFontHeight = (double)baseFontSize;
        }

        int edgeLane = fromEdgeLane;

        if (edgeLane < 0) {
            edgeLane = 0;
        }

        double labelHeight = baseFontHeight * (double)fromFontSize / (double)baseFontSize;
        double maxFontSize = (double)(
            baseFontSize + fromHigherCount * 2
        );
        double maxLabelHeight = baseFontHeight * maxFontSize / (double)baseFontSize;
        double edgeInset = labelHeight / 2.0 + (double)fromDrawProperties.elliotPixelDistance;

        edgeInset += (double)edgeLane * (
            maxLabelHeight + (double)fromDrawProperties.elliotPixelDistance
        );

        double maxInset = ((double)chartHeight - 1.0) / 2.0;

        if (edgeInset > maxInset) {
            edgeInset = maxInset;
        }

        double pricePerPixel = (priceMax - priceMin) / ((double)chartHeight - 1.0);
        double topPrice = priceMax - edgeInset * pricePerPixel;
        double bottomPrice = priceMin + edgeInset * pricePerPixel;

        if (fromPrice > topPrice) {
            return topPrice;
        }

        if (fromPrice < bottomPrice) {
            return bottomPrice;
        }

        return fromPrice;
    }
};

#endif // MSTNG_DRAW_ELLIOT_WAVE_LABEL_POSITION_MQH
