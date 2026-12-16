//+------------------------------------------------------------------+
//|                                            DrawElliotSummary.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_SUMMARY_MQH
#define MSTNG_DRAW_ELLIOT_SUMMARY_MQH

#include <Mstng\Draw\DrawProperties.mqh>
#include <Mstng\Draw\DrawPropertiesElliot.mqh>
#include <Mstng\Draw\Panel\Adapter\ElliotPanelLiveAdapter.mqh>
#include <Mstng\Draw\Panel\DrawElliotTable.mqh>
#include <Mstng\Elliot\ElliotAll.mqh>
#include <Mstng\Util\UtilAll.mqh>

/**
 * Elliotサマリー表の列種別。
 */
enum ElliotColmun {
    COLMUN_TIME_FRAME,
    COLMUN_BUYSELL,
    COLMUN_EMA200_BUYSELL,
    COLMUN_PRICE_MOVEMENT,
    COLMUN_STOCHASTIC_MAIN_ORDER,
    COLMUN_STOCHASTIC_SHORT,
    COLMUN_STOCHASTIC_MIDDLE,
    COLMUN_STOCHASTIC_LONG,
    COLMUN_GMMA_TREND,
    COLMUN_GMMA_CROSS,
    COLMUN_IMPULSE,
    COLMUN_FRACTAL,
    COLMUN_ELLIOT
};

/**
 * 共通パネルを接続していない場合に使用する従来のサマリー表。
 * 見出しと明細は共通5列の描画処理に補助列を組み合わせる。
 */
class DrawElliotSummary {
public:
    /**
     * 初回の表描画まで列設定の生成を遅らせる。
     */
    DrawElliotSummary(const bool fromSimpleDisplay = false) {
        this.simpleDisplay = fromSimpleDisplay;
    }

    /**
     * 1行分のElliotサマリーを描画する。
     *
     * @param elliot 表示対象Elliot
     * @param objY Y座標
     */
    void drawRow(Elliot &elliot, int objY, const DrawProperties &fromProperties) {
        color fontColorAll = clrWhite;
        string timeFrameLabel = elliot.marketContext.timeFrameLabel;
        string preName = "Elliot" + timeFrameLabel;
        Wave *latestWave = elliot.getLatestWave();
        if (latestWave == NULL) {
            return;
        }

        ElliotTableRowData row;
        if (!ElliotPanelLiveAdapter::fillTableRow(elliot, latestWave, row)) {
            return;
        }

        ElliotTablePalette palette;
        palette.upColor = fromProperties.elliotUpColor;
        palette.downColor = fromProperties.elliotDownColor;
        palette.unconfirmedUpColor = fromProperties.elliotMikakuteiUpColor;
        palette.unconfirmedDownColor = fromProperties.elliotMikakuteiDownColor;
        fontColorAll = ElliotTableFormatter::cellColor(row, 1, palette);

        ElliotTableLayout layout;
        this.prepareLayout(layout, objY, fromProperties.elliotAlertSize, false, fromProperties);
        layout.tooltips[3] = ElliotPanelLiveAdapter::getPriceMovementTooltip(elliot.oscillator.priceMovement);

        if (this.columnXs[COLMUN_STOCHASTIC_MAIN_ORDER] >= 0) {
            string text = "SMO";

            color fontColor = elliot.oscillator.getStochasticMainOrderColor();
            string smoText = elliot.oscillator.getStochasticMainOrderText();

            DrawUtil::setLabel(preName + text, fromProperties.elliotFontFace, fontColor,
                            fromProperties.elliotAlertSize / 2, smoText, this.columnXs[COLMUN_STOCHASTIC_MAIN_ORDER], objY + 10);
        }

        if (this.columnXs[COLMUN_STOCHASTIC_SHORT] >= 0) {
            string text = "S";
            int stochasticCount = elliot.oscillator.stochasticShort.count;

            color fontColor = this.getColor(stochasticCount, fromProperties);

            DrawUtil::setLabel(preName + text, fromProperties.elliotFontFace, fontColor,
                                (fromProperties.elliotAlertSize / 2), StringUtil::addSign(stochasticCount), this.columnXs[COLMUN_STOCHASTIC_SHORT], objY + 10);
        }

        if (this.columnXs[COLMUN_STOCHASTIC_MIDDLE] >= 0) {
            string text = "M";
            int stochasticMiddleCount = elliot.oscillator.stochasticMiddle.count;

            color fontColor = this.getColor(stochasticMiddleCount, fromProperties);

            DrawUtil::setLabel(preName + text, fromProperties.elliotFontFace, fontColor,
                                (fromProperties.elliotAlertSize / 2), StringUtil::addSign(stochasticMiddleCount), this.columnXs[COLMUN_STOCHASTIC_MIDDLE], objY + 10);
        }

        if (this.columnXs[COLMUN_STOCHASTIC_LONG] >= 0) {
            string text = "L";
            int stochasticLongCount = elliot.oscillator.stochasticLong.count;

            color fontColor = this.getColor(stochasticLongCount, fromProperties);

            DrawUtil::setLabel(preName + text, fromProperties.elliotFontFace, fontColor,
                                (fromProperties.elliotAlertSize / 2), StringUtil::addSign(stochasticLongCount), this.columnXs[COLMUN_STOCHASTIC_LONG], objY + 10);
        }

        if (this.columnXs[COLMUN_GMMA_TREND] >= 0) {
            int gmmaTrendCount = elliot.oscillator.gmmaTrendCount;
            string text = "GT";
            color fontColor = this.getColor(gmmaTrendCount, fromProperties);

            int fontSize = fromProperties.elliotAlertSize;

            if (MathAbs(gmmaTrendCount) >= 100) {
                fontSize -= 6;
            }

            DrawUtil::setLabel(preName + text, fromProperties.elliotFontFace, fontColor,
                            fontSize, StringUtil::addSign(gmmaTrendCount), this.columnXs[COLMUN_GMMA_TREND], objY);
        }

        if (this.columnXs[COLMUN_GMMA_CROSS] >= 0) {
            int gmmaCrossCount = elliot.oscillator.gmmaCrossCount;
            string text = "GC";
            color fontColor = this.getColor(gmmaCrossCount, fromProperties);

            int fontSize = fromProperties.elliotAlertSize;

            if (MathAbs(gmmaCrossCount) >= 100) {
                fontSize -= 6;
            }

            DrawUtil::setLabel(preName + text, fromProperties.elliotFontFace, fontColor,
                            fontSize, StringUtil::addSign(gmmaCrossCount), this.columnXs[COLMUN_GMMA_CROSS], objY);
        }

        if (this.columnXs[COLMUN_FRACTAL] >= 0) {
            string text = "PLE";
            color fontColor = fontColorAll;

            string pleText = " ";

            if (!StringUtil::isEmpty(latestWave.previousLastElliotLabel)) {
                pleText = latestWave.previousLastElliotLabel;

                if (pleText == "A" || pleText == "E") {
                    fontColor = clrWhite;
                }
            }

            DrawUtil::setLabel(preName + text, fromProperties.elliotFontFace, fontColor,
                                fromProperties.elliotAlertSize, pleText, this.columnXs[COLMUN_FRACTAL], objY);
        }

        DrawElliotTable::drawRow(0, Constant::PREFIX + preName, row,
            elliot.marketContext.digits, palette, layout);

        this.setPipeAll(preName, objY, fromProperties);
    }

    /**
     * サマリー表のヘッダを描画する。
     */
    void drawHeader(const DrawProperties &fromProperties) {
        string preName = "ElliotLabel";
        color fontColor = clrWhite;
        int size = 20;
        int objY = 10;
        string text = "";

        ElliotTableLayout layout;
        this.prepareLayout(layout, objY, size, true, fromProperties);

        if (this.columnXs[COLMUN_STOCHASTIC_MAIN_ORDER] >= 0) {
            text = "SMO";
            DrawUtil::setLabel(preName + text, fromProperties.elliotFontFace, fontColor, size, text, this.columnXs[COLMUN_STOCHASTIC_MAIN_ORDER], objY + 10);
        }

        if (this.columnXs[COLMUN_STOCHASTIC_SHORT] >= 0) {
            text = "S";
            DrawUtil::setLabel(preName + text, fromProperties.elliotFontFace, fontColor, size, text, this.columnXs[COLMUN_STOCHASTIC_SHORT] + 10, objY + 10);
        }

        if (this.columnXs[COLMUN_STOCHASTIC_MIDDLE] >= 0) {
            text = "M";
            DrawUtil::setLabel(preName + text, fromProperties.elliotFontFace, fontColor, size, text, this.columnXs[COLMUN_STOCHASTIC_MIDDLE] + 10, objY + 10);
        }

        if (this.columnXs[COLMUN_STOCHASTIC_LONG] >= 0) {
            text = "L";
            DrawUtil::setLabel(preName + text, fromProperties.elliotFontFace, fontColor, size, text, this.columnXs[COLMUN_STOCHASTIC_LONG] + 10, objY + 10);
        }

        if (this.columnXs[COLMUN_GMMA_TREND] >= 0) {
            text = "GT";
            DrawUtil::setLabel(preName + text, fromProperties.elliotFontFace, fontColor, size, text, this.columnXs[COLMUN_GMMA_TREND], objY + 10);
        }

        if (this.columnXs[COLMUN_GMMA_CROSS] >= 0) {
            text = "GC";
            DrawUtil::setLabel(preName + text, fromProperties.elliotFontFace, fontColor, size, text, this.columnXs[COLMUN_GMMA_CROSS], objY + 10);
        }

        if (this.columnXs[COLMUN_IMPULSE] >= 0) {
            text = "Impulse";
            DrawUtil::setLabel(preName + text, fromProperties.elliotFontFace, fontColor, size - 3, text, this.columnXs[COLMUN_IMPULSE], objY + 10);
        }

        if (this.columnXs[COLMUN_FRACTAL] >= 0) {
            text = "PLE";
            DrawUtil::setLabel(preName + text, fromProperties.elliotFontFace, fontColor, size, text, this.columnXs[COLMUN_FRACTAL], objY + 10);
        }

        DrawElliotTable::drawHeader(0, Constant::PREFIX + preName, layout);
        this.setPipeAll(preName, objY, fromProperties);
    }

    /**
     * 列境界のパイプ文字列を描画する。
     */
    void setPipeAll(string objectName, int objY, const DrawProperties &fromProperties) {
        this.prepareColumns();
        for (int i = 0; i < COLMUN_ELLIOT; i++) {
            if (this.columnXs[i] >= 0) {
                DrawUtil::setLabel(objectName + "Pipe" + IntegerToString(i), fromProperties.elliotFontFace, clrWhite,
                    fromProperties.elliotAlertSize, "|", this.columnXs[i] + this.columnWidths[i] - 15, objY);
            }
        }
    }

private:
    /** 通常表の簡易表示を使用する場合true。 */
    bool simpleDisplay;

    /** 列表示設定のリスト。時間軸ごとに表示可否と幅を保持する。 */
    CArrayObj drawPropertiesElliotList;

    /** 通常表の各列の左端。非表示列は-1。 */
    int columnXs[COLMUN_ELLIOT + 1];

    /** 通常表の各列の幅。 */
    int columnWidths[COLMUN_ELLIOT + 1];

    /**
     * 列表示設定をリストに追加する。
     *
     * @param isVisible 列表示フラグ
     * @param width 列幅
     */
    void addDrawPropertiesElliotList(bool isVisible, int width) {
        DrawPropertiesElliot *drawPropertiesElliot = new DrawPropertiesElliot(isVisible, width);

        this.drawPropertiesElliotList.Add(drawPropertiesElliot);
    }

    /**
     * 対象インデックスの列表示設定を参照し、表示可否と列幅を返す。
     *
     * @param index 列インデックス
     * @param width 列幅を格納する変数
     * @return 表示対象ならtrue
     */
    bool isVisible(int index, int &width) {
        bool isVisible = false;

        DrawPropertiesElliot *drawPropertiesElliot = this.drawPropertiesElliotList.At(index);

        if (drawPropertiesElliot != NULL) {
            isVisible = drawPropertiesElliot.isVisible;
            width = drawPropertiesElliot.width;
        }

        return isVisible;
    }

    /**
     * 共通パネルだけを使用する描画では通常表の列オブジェクトを生成しない。
     */
    void prepareColumns() {
        if (this.drawPropertiesElliotList.Total() > 0) {
            return;
        }

        this.addDrawPropertiesElliotList(true, 90); // COLMUN_TIME_FRAME
        this.addDrawPropertiesElliotList(true, 110);    // COLMUN_BUYSELL
        this.addDrawPropertiesElliotList(true, 110);    // COLMUN_EMA200_BUYSELL
        this.addDrawPropertiesElliotList(true, 160);    // COLMUN_PRICE_MOVEMENT
        this.addDrawPropertiesElliotList(false, 70);     // COLMUN_STOCHASTIC_MAIN_ORDER
        this.addDrawPropertiesElliotList(!this.simpleDisplay, 50);    // COLMUN_STOCHASTIC_SHORT
        this.addDrawPropertiesElliotList(!this.simpleDisplay, 50);    // COLMUN_STOCHASTIC_MIDDLE
        this.addDrawPropertiesElliotList(!this.simpleDisplay, 50);    // COLMUN_STOCHASTIC_LONG
        this.addDrawPropertiesElliotList(!this.simpleDisplay, 90);    // COLMUN_GMMA_TREND
        this.addDrawPropertiesElliotList(!this.simpleDisplay, 90);    // COLMUN_GMMA_CROSS
        this.addDrawPropertiesElliotList(false, 90);    // COLMUN_IMPULSE
        this.addDrawPropertiesElliotList(false, 90);    // COLMUN_FRACTAL
        this.addDrawPropertiesElliotList(true, 120);    // COLMUN_ELLIOT

        int left = 0;
        for (int i = 0; i <= COLMUN_ELLIOT; i++) {
            this.columnXs[i] = -1;
            this.columnWidths[i] = 0;
            if (this.isVisible(i, this.columnWidths[i])) {
                this.columnXs[i] = left;
                left += this.columnWidths[i];
            }
        }
    }

    /**
     * 見出しと明細で同じ列位置を使い、文字サイズと縦補正だけを切り替える。
     */
    void prepareLayout(ElliotTableLayout &fromLayout, const int fromTop, const int fromSize, const bool fromHeader,
            const DrawProperties &fromProperties) {
        this.prepareColumns();
        fromLayout.originY = fromTop;
        fromLayout.fontFace = fromProperties.elliotFontFace;
        for (int i = 0; i < 5; i++) {
            int column = i;
            if (i == 4) {
                column = COLMUN_ELLIOT;
            }

            fromLayout.columnVisible[i] = this.columnXs[column] >= 0;
            fromLayout.columnXs[i] = this.columnXs[column];
            fromLayout.columnWidths[i] = this.columnWidths[column];
            fromLayout.columnFontSizes[i] = fromSize;
            if (fromHeader) {
                fromLayout.columnYOffsets[i] = 10;
            }
        }

        if (fromHeader) {
            fromLayout.columnFontSizes[0] = fromSize - 6;
            fromLayout.columnYOffsets[0] = 15;
        } else {
            fromLayout.columnFontSizes[3] = fromSize / 2;
            fromLayout.columnYOffsets[3] = 10;
        }
    }

    /**
     * 値の符号に応じて描画用フォントカラーを返す。
     *
     * @param value 判定値。正: 上方向、負: 下方向
     * @return フォント色
     */
    color getColor(int value, const DrawProperties &fromProperties) {
        if (value == 0) {
            return clrWhite;
        }

        color fontColor = fromProperties.elliotUpColor;

        if (value < 0) {
            fontColor = fromProperties.elliotDownColor;
        }

        return fontColor;
    }
};

#endif // MSTNG_DRAW_ELLIOT_SUMMARY_MQH
