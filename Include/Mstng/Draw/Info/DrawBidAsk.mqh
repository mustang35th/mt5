//+------------------------------------------------------------------+
//|                                                   DrawBidAsk.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_BID_ASK_MQH
#define MSTNG_DRAW_BID_ASK_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Info\DrawZigZagElliotInfoLayout.mqh>
#include <Mstng\Util\RateUtil.mqh>

/**
 * Ask・Bid・スプレッドの値と項目名を差分描画し、反映済みの文字と色を保持する。
 */
class DrawBidAsk {
public:
    /**
     * 初回描画時に全ラベルを準備する。
     */
    DrawBidAsk() {
        this.lastBidAskLabelCheckTick = 0;
        this.bidAskTextValuesValid = false;

        for (int i = 0; i < 6; i++) {
            this.bidAskLabelReady[i] = false;
            this.bidAskLabelTexts[i] = "";
            this.bidAskLabelColors[i] = clrNONE;
        }
    }

    /**
     * ラベル削除時や情報欄の移動時に固定設定の再反映を予約する。
     */
    void invalidate() {
        for (int i = 0; i < 6; i++) {
            this.bidAskLabelReady[i] = false;
        }
    }

    /**
     * 市場コンテキストを使用してBid、Askおよびスプレッドを描画する。
     *
     * ラベルの存在は未準備時と1秒経過後の描画時だけ確認する。
     * 価格・色は描画呼び出しごとに変更を反映する。
     * 同じ銘柄・小数桁数・数値では、反映済みラベルの文字を再利用する。
     *
     * @param fromMarketContext 描画対象の市場コンテキスト
     * @param fromRightDistance チャート右端から情報欄までの距離
     * @param fromFontFace 情報欄のフォント
     */
    void draw(MarketContext &fromMarketContext, const int fromRightDistance, const string &fromFontFace) {
        this.infoRightDistance = fromRightDistance;
        this.fontFace = fromFontFace;

        const ulong labelCheckIntervalMilliseconds = 1000;
        ulong currentTick = GetTickCount64();
        bool checkLabelExistence =
            currentTick - this.lastBidAskLabelCheckTick >= labelCheckIntervalMilliseconds;
        if (checkLabelExistence) {
            this.lastBidAskLabelCheckTick = currentTick;
        }

        MqlTick tick;
        int digits = fromMarketContext.digits;
        double spread = 0.0;

        bool isSuccess = SymbolInfoTick(fromMarketContext.symbolName, tick);

        if (isSuccess) {
            spread = RateUtil::getDiffPips(tick.bid, tick.ask, fromMarketContext);
        }

        bool canReuseTextValues = isSuccess && this.bidAskTextValuesValid
            && this.bidAskTextSymbolName == fromMarketContext.symbolName
            && this.bidAskTextDigits == digits;

        string text = "";

        if (isSuccess) {
            text = this.getBidAskValueText(0, tick.ask, digits, canReuseTextValues);
        }

        this.updateBidAskLabel(3, "AskTitle", "A:", 0, 116, clrAqua, checkLabelExistence);
        this.updateBidAskLabel(0, "Ask", text,
            DrawZigZagElliotInfoLayout::getPriceValueRightOffset(), 116, clrAqua, checkLabelExistence, ANCHOR_RIGHT_UPPER);

        text = "";

        if (isSuccess) {
            text = this.getBidAskValueText(1, tick.bid, digits, canReuseTextValues);
        }

        this.updateBidAskLabel(4, "BidTitle", "B:", 0, 146, clrHotPink, checkLabelExistence);
        this.updateBidAskLabel(1, "Bid", text,
            DrawZigZagElliotInfoLayout::getPriceValueRightOffset(), 146, clrHotPink, checkLabelExistence, ANCHOR_RIGHT_UPPER);

        text = "";
        color spreadColor = clrSilver;

        if (isSuccess) {
            text = this.getBidAskValueText(2, spread, 1, canReuseTextValues);
            if (spread > 5.0) {
                spreadColor = clrOrange;
            }
        }

        this.updateBidAskLabel(5, "SpreadTitle", "S:",
            DrawZigZagElliotInfoLayout::getSecondaryTitleLeftOffset(), 116, spreadColor, checkLabelExistence);
        this.updateBidAskLabel(2, "Spread", text,
            DrawZigZagElliotInfoLayout::getSecondaryValueLeftOffset(), 116, spreadColor, checkLabelExistence);

        this.bidAskTextValuesValid = isSuccess;
        if (isSuccess) {
            this.bidAskTextSymbolName = fromMarketContext.symbolName;
            this.bidAskTextDigits = digits;
            this.bidAskTextValues[0] = tick.ask;
            this.bidAskTextValues[1] = tick.bid;
            this.bidAskTextValues[2] = spread;
        }
    }

private:
    /** チャート右端から情報欄までの距離。 */
    int infoRightDistance;

    /** 情報欄のフォント。 */
    string fontFace;

    /** Ask・Bid・Spreadラベルの初期設定および文字・色反映が成功した場合true。 */
    bool bidAskLabelReady[6];

    /** レートラベル6件の存在を定期確認した最後の単調増加時刻。単位: ミリ秒。 */
    ulong lastBidAskLabelCheckTick;

    /** Ask・Bid・Spreadラベルへ最後に反映した文字。 */
    string bidAskLabelTexts[6];

    /** Ask・Bid・Spreadラベルへ最後に反映した色。 */
    color bidAskLabelColors[6];

    /** 直前のティック取得が成功し、文字生成元の数値を保持している場合true。 */
    bool bidAskTextValuesValid;

    /** 保持した文字生成元の銘柄名。 */
    string bidAskTextSymbolName;

    /** 保持したAsk・Bidの文字生成元の小数桁数。 */
    int bidAskTextDigits;

    /** 直前に取得したAsk・Bidと計算したSpreadの数値。 */
    double bidAskTextValues[3];

    /**
     * 数値が同じ反映済みレートラベルは、文字列へ再変換せずに再利用する。
     *
     * @param fromIndex Ask・Bid・Spreadの値0～2に対応するキャッシュ番号。
     * @param fromValue 表示する数値。
     * @param fromDigits 表示する小数桁数。
     * @param fromCanReuse 同じ銘柄・小数桁数の数値を保持している場合true。
     * @return 今回反映する表示文字。
     */
    string getBidAskValueText(int fromIndex, double fromValue, int fromDigits, bool fromCanReuse) {
        if (fromCanReuse && this.bidAskLabelReady[fromIndex]
            && this.bidAskTextValues[fromIndex] == fromValue) {
            return this.bidAskLabelTexts[fromIndex];
        }

        return DoubleToString(fromValue, fromDigits);
    }

    /**
     * レートラベルを再利用し、表示文字と色をそれぞれ変更時だけ更新する。
     *
     * 全体再描画時は即座に、手動削除時は次回の定期確認で固定設定ごと復元する。
     * 設定に失敗した場合はキャッシュを確定せず、次回描画で再試行する。
     *
     * @param fromIndex Ask・Bid・Spreadの値0～2・項目名3～5に対応するキャッシュ番号
     * @param fromObjectName 共通接頭辞を除いたラベル名
     * @param fromText 表示文字
     * @param fromX 情報欄左端からのX位置
     * @param fromY Y座標
     * @param fromColor 表示色
     * @param fromCheckExistence 定期的な存在確認を行う場合true。
     * @param fromAnchor 左揃え・右揃えの基準点
     */
    void updateBidAskLabel(
        int fromIndex,
        string fromObjectName,
        string fromText,
        int fromX,
        int fromY,
        color fromColor,
        bool fromCheckExistence,
        ENUM_ANCHOR_POINT fromAnchor = ANCHOR_LEFT_UPPER
    ) {
        string objectName = Constant::PREFIX + fromObjectName;

        if ((!this.bidAskLabelReady[fromIndex] || fromCheckExistence)
                && ObjectFind(0, objectName) < 0) {
            this.bidAskLabelReady[fromIndex] = false;

            if (!ObjectCreate(0, objectName, OBJ_LABEL, 0, 0, 0)) {
                return;
            }
        }

        bool initializeProperties = !this.bidAskLabelReady[fromIndex];
        this.bidAskLabelReady[fromIndex] = false;
        if (initializeProperties) {
            if (!ObjectSetInteger(0, objectName, OBJPROP_CORNER, CORNER_RIGHT_UPPER)
                    || !ObjectSetInteger(0, objectName, OBJPROP_ANCHOR, fromAnchor)
                    || !ObjectSetString(0, objectName, OBJPROP_FONT, this.fontFace)
                    || !ObjectSetInteger(0, objectName, OBJPROP_FONTSIZE, 20)
                    || !ObjectSetInteger(0, objectName, OBJPROP_XDISTANCE,
                        DrawZigZagElliotInfoLayout::getXDistance(this.infoRightDistance, fromX))
                    || !ObjectSetInteger(0, objectName, OBJPROP_YDISTANCE, fromY)) {
                return;
            }
        }

        if (initializeProperties || this.bidAskLabelColors[fromIndex] != fromColor) {
            if (!ObjectSetInteger(0, objectName, OBJPROP_COLOR, fromColor)) {
                return;
            }
        }

        if (initializeProperties || this.bidAskLabelTexts[fromIndex] != fromText) {
            if (!ObjectSetString(0, objectName, OBJPROP_TEXT, fromText)) {
                return;
            }
        }

        this.bidAskLabelTexts[fromIndex] = fromText;
        this.bidAskLabelColors[fromIndex] = fromColor;
        this.bidAskLabelReady[fromIndex] = true;
    }
};

#endif // MSTNG_DRAW_BID_ASK_MQH
