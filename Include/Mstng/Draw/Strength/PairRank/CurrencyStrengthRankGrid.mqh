//+------------------------------------------------------------------+
//|                                     CurrencyStrengthRankGrid.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_RANK_GRID_MQH
#define MSTNG_CURRENCY_STRENGTH_RANK_GRID_MQH

#include <Mstng\Constant\ConstantCurrency.mqh>
#include <Mstng\Draw\Strength\PairRank\CurrencyStrengthRankLayout.mqh>

/**
 * 通貨順位の目盛線と境界線を作成し、表示位置に追従させる。
 */
class CurrencyStrengthRankGrid {
public:
    /**
     * 配置とグリッドの色を初期化する。
     */
    void initialize(CurrencyStrengthRankLayout *fromLayout) {
        this.layout = fromLayout;
        this.rankGridColor = C'45,45,45';
        this.rankGridBoundaryColor = C'90,90,90';
    }

    /**
     * 8順位の横罫線と期間列の中央縦線を生成する。
     *
     * 外枠は生成せず、横罫線を共通情報欄の左右端へ揃える。
     *
     * @return 生成に成功した場合true。
     */
    bool createRankGrid() {
        int gridTopOffset = this.layout.getRankGridTopOffset();
        int horizontalRightOffset = 0;
        int horizontalWidth = this.layout.panelWidth;

        for (int i = 0; i <= 8; i++) {
            color lineColor = this.rankGridColor;

            if (i == 0 || i == 8) {
                lineColor = this.rankGridBoundaryColor;
            }

            if (!this.createRankGridLine(
                "RankGridHorizontal" + IntegerToString(i),
                horizontalRightOffset,
                gridTopOffset + i * this.layout.rankRowHeight,
                horizontalWidth,
                1,
                lineColor
            )) {
                return false;
            }
        }

        int centerTopOffset = 27;
        int gridBottomOffset = gridTopOffset + 8 * this.layout.rankRowHeight;

        return this.createRankGridLine(
            "RankGridCenter",
            this.layout.panelWidth / 2,
            centerTopOffset,
            1,
            gridBottomOffset - centerTopOffset + 1,
            this.rankGridBoundaryColor
        );
    }

    /**
     * 保存済みの罫線を現在のパネル位置へ再配置する。
     */
    void repositionRankGrid() {
        int gridTopOffset = this.layout.getRankGridTopOffset();

        for (int i = 0; i <= 8; i++) {
            this.setRankGridLinePosition(
                "RankGridHorizontal" + IntegerToString(i),
                0,
                gridTopOffset + i * this.layout.rankRowHeight,
                this.layout.panelWidth
            );
        }

        this.setRankGridLinePosition(
            "RankGridCenter",
            this.layout.panelWidth / 2,
            27,
            1
        );
    }

private:
    /** 所有元の順位パネルと共有する配置。 */
    CurrencyStrengthRankLayout *layout;

    /** 順位行の罫線色。 */
    color rankGridColor;

    /** 順位領域境界と中央線の色。 */
    color rankGridBoundaryColor;

    /**
     * 順位罫線用の矩形ラベルを生成する。
     *
     * @param fromNameSuffix オブジェクト名の末尾。
     * @param fromRightOffset パネル右端からの位置。
     * @param fromTopOffset パネル上端からの位置。
     * @param fromWidth 横幅。
     * @param fromHeight 高さ。
     * @param fromColor 罫線色。
     * @return 生成に成功した場合true。
     */
    bool createRankGridLine(
        string fromNameSuffix,
        int fromRightOffset,
        int fromTopOffset,
        int fromWidth,
        int fromHeight,
        color fromColor
    ) {
        string objectName = this.layout.objectPrefix + fromNameSuffix;

        if (!ObjectCreate(
            this.layout.chartId,
            objectName,
            OBJ_RECTANGLE_LABEL,
            0,
            0,
            0
        )) {
            return false;
        }

        ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_CORNER, this.layout.corner);
        this.setRankGridLinePosition(
            fromNameSuffix,
            fromRightOffset,
            fromTopOffset,
            fromWidth
        );
        ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_XSIZE, fromWidth);
        ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_YSIZE, fromHeight);
        ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_BGCOLOR, fromColor);
        ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_BORDER_TYPE, BORDER_FLAT);
        ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_COLOR, fromColor);
        ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_STYLE, STYLE_SOLID);
        ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_WIDTH, 1);
        ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_BACK, false);
        ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_SELECTABLE, false);
        ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_SELECTED, false);
        ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_HIDDEN, true);
        ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_ZORDER, 1);

        return true;
    }

    /**
     * 罫線を右上基準の固定座標へ配置する。
     *
     * @param fromNameSuffix オブジェクト名の末尾。
     * @param fromRightOffset パネル右端からの位置。
     * @param fromTopOffset パネル上端からの位置。
     * @param fromWidth 罫線の横幅。
     */
    void setRankGridLinePosition(
        string fromNameSuffix,
        int fromRightOffset,
        int fromTopOffset,
        int fromWidth
    ) {
        string objectName = this.layout.objectPrefix + fromNameSuffix;

        bool xSucceeded = ObjectSetInteger(
            this.layout.chartId,
            objectName,
            OBJPROP_XDISTANCE,
            this.layout.xDistance + fromRightOffset + fromWidth
        );
        bool ySucceeded = ObjectSetInteger(
            this.layout.chartId,
            objectName,
            OBJPROP_YDISTANCE,
            this.layout.yDistance + fromTopOffset
        );

        if (!xSucceeded || !ySucceeded) {
            this.layout.positionsReady = false;
        }
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_RANK_GRID_MQH
