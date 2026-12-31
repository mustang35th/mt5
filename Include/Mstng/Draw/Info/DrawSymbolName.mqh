//+------------------------------------------------------------------+
//|                                               DrawSymbolName.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_SYMBOL_NAME_MQH
#define MSTNG_DRAW_SYMBOL_NAME_MQH

#include <Mstng\Constant\ConstantCurrency.mqh>
#include <Mstng\Constant\SymbolNameInfoAll.mqh>
#include <Mstng\Draw\Info\DrawInfoLabels.mqh>
#include <Mstng\Draw\Info\DrawZigZagElliotInfoLayout.mqh>

/**
 * 銘柄名を通貨ごとに配色し、接頭辞・接尾辞とGMO対象の目印を描画する。
 */
class DrawSymbolName {
public:
    /**
     * 次回描画時に銘柄の通貨情報と幅を取得し直す。
     */
    void reset() {
        this.symbolLabelName = "";
    }

    /**
     * 銘柄名を通貨固有色で分け、GMO対象には末尾へ金色の[G]を付ける。
     * 文字幅と通貨情報は銘柄変更時だけ取得し、取得失敗時は再試行する。
     */
    void draw(DrawInfoLabels &fromLabels, const string fromSymbolName, const string &fromFontFace) {
        const int indices[4] = {infoSymbolPrefix, infoSymbolBase, infoSymbolQuote, infoSymbolSuffix};
        if (this.symbolLabelName != fromSymbolName) {
            this.prepareSymbolLabelLayout(fromSymbolName, fromFontFace);

            for (int i = 0; i < 4; i++) {
                fromLabels.invalidate(indices[i]);
            }
        }

        for (int i = 0; i < 4; i++) {
            int cacheIndex = indices[i];
            string objectName = "TodayRateSymbol";
            if (i > 0) {
                objectName += IntegerToString(i);
            }

            // 空文字ではMT5の既定文字が出るため、空の部分には空白を設定する。
            string text = this.symbolLabelTexts[i];
            if (text == "") {
                text = " ";
            }

            fromLabels.update(cacheIndex, objectName, this.symbolLabelColors[i], this.symbolFontSize,
                text, this.symbolLabelOffsets[i], 0, this.symbolLabelTooltip);
        }
    }

private:
    /** 通貨別の文字列・色・位置を確定した銘柄名。 */
    string symbolLabelName;

    /** 銘柄名とGMO対象の目印を説明するツールチップ。 */
    string symbolLabelTooltip;

    /** 銘柄の接頭辞・基軸通貨・決済通貨・GMO目印を含む接尾辞。 */
    string symbolLabelTexts[4];

    /** 銘柄名の各部分に対応する表示色。 */
    color symbolLabelColors[4];

    /** 銘柄名の幅計測と描画で共用する文字サイズ。 */
    int symbolFontSize;

    /** 銘柄名の各部分を描く情報欄左端からの距離。 */
    int symbolLabelOffsets[4];

    /**
     * GMO対象判定と銘柄名の通貨部分・各文字の開始位置を保持する。
     * 分割できない銘柄は元の名前を金色で表示する。
     *
     * @param fromSymbolName 接頭辞・接尾辞を含む元の銘柄名。
     * @param fromFontFace 幅の計測に使う表示フォント。
     */
    void prepareSymbolLabelLayout(const string fromSymbolName, const string &fromFontFace) {
        this.reset();
        for (int i = 0; i < 4; i++) {
            this.symbolLabelTexts[i] = "";
            this.symbolLabelColors[i] = clrGold;
            this.symbolLabelOffsets[i] = 0;
        }

        SymbolNameInfoAll symbolNameInfoAll;
        symbolNameInfoAll.setGmo();
        string gmoSuffix = "";
        this.symbolLabelTooltip = fromSymbolName;
        if (symbolNameInfoAll.isUniqueTarget(fromSymbolName)) {
            gmoSuffix = " [G]";
            this.symbolLabelTooltip += "\n[G]: GMO対象通貨ペア（メールと共通の登録一覧）";
        }

        string displaySymbolName = fromSymbolName + gmoSuffix;
        this.symbolFontSize = DrawZigZagElliotInfoLayout::getHeaderFontSize(StringLen(displaySymbolName));
        this.symbolLabelTexts[0] = displaySymbolName;
        string baseCurrency = "";
        string quoteCurrency = "";
        if (!SymbolInfoString(fromSymbolName, SYMBOL_CURRENCY_BASE, baseCurrency)
                || !SymbolInfoString(fromSymbolName, SYMBOL_CURRENCY_PROFIT, quoteCurrency)) {
            return;
        }

        StringToUpper(baseCurrency);
        StringToUpper(quoteCurrency);
        if (baseCurrency == "" || quoteCurrency == "") {
            return;
        }

        string normalizedSymbol = fromSymbolName;
        StringToUpper(normalizedSymbol);
        int pairPosition = StringFind(normalizedSymbol, baseCurrency + quoteCurrency);
        if (pairPosition < 0) {
            this.symbolLabelName = fromSymbolName;

            return;
        }

        int positions[4];
        positions[0] = 0;
        positions[1] = pairPosition;
        positions[2] = positions[1] + StringLen(baseCurrency);
        positions[3] = positions[2] + StringLen(quoteCurrency);
        int offsets[4] = {0, 0, 0, 0};
        if (!TextSetFont(fromFontFace, -10 * this.symbolFontSize)) {
            return;
        }

        for (int i = 1; i < 4; i++) {
            if (positions[i] == 0) {
                continue;
            }

            uint textWidth = 0;
            uint textHeight = 0;
            if (!TextGetSize(StringSubstr(displaySymbolName, 0, positions[i]), textWidth, textHeight)
                    || textWidth == 0) {
                return;
            }

            offsets[i] = (int)textWidth;
        }

        for (int i = 0; i < 3; i++) {
            this.symbolLabelTexts[i] = "";
            if (positions[i + 1] > positions[i]) {
                this.symbolLabelTexts[i] = StringSubstr(displaySymbolName, positions[i], positions[i + 1] - positions[i]);
            }

            this.symbolLabelOffsets[i] = offsets[i];
        }

        if (positions[3] < StringLen(displaySymbolName)) {
            this.symbolLabelTexts[3] = StringSubstr(displaySymbolName, positions[3]);
        }

        this.symbolLabelOffsets[3] = offsets[3];
        this.symbolLabelColors[1] = ConstantCurrency::getColor(baseCurrency);
        this.symbolLabelColors[2] = ConstantCurrency::getColor(quoteCurrency);
        this.symbolLabelName = fromSymbolName;
    }
};

#endif // MSTNG_DRAW_SYMBOL_NAME_MQH
