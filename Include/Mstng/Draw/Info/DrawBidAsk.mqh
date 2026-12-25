//+------------------------------------------------------------------+
//|                                                   DrawBidAsk.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_BID_ASK_MQH
#define MSTNG_DRAW_BID_ASK_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Cache\DrawLayerOrder.mqh>
#include <Mstng\Draw\Info\BidAskDrawTiming.mqh>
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
        this.ownsLabels = false;
        this.timerChecks = false;
        this.lastBidAskLabelCheckTick = 0;
        this.nextBidAskLabelCheckIndex = 0;
        this.remainingRepairChecks = 0;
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
     * この描画で使用したメインチャートの気配ラベルだけを終了時に削除する。
     * 削除失敗時はデストラクタから再試行できるようにする。
     */
    void clear() {
        if (!this.ownsLabels) {
            return;
        }

        if (ObjectsDeleteAll(0, this.getPrefix(), 0, OBJ_LABEL) >= 0) {
            this.ownsLabels = false;
        }

        this.invalidate();
    }

    /**
     * 通常チャートでは定期確認だけをタイマーに移す。
     */
    void setTimerChecks(const bool fromEnabled) {
        this.timerChecks = fromEnabled;
    }

    /**
     * 初回描画後に確認時刻を迎えた場合だけタイマーから再描画する。
     */
    bool isTimerCheckDue() {
        return this.timerChecks && this.ownsLabels && this.checkDue(GetTickCount64());
    }

    /**
     * 市場コンテキストを使用してBid、Askおよびスプレッドを描画する。
     *
     * 未準備のラベルは直ちに、準備済みは10秒ごとに1件ずつ確認する。欠落検出後は一巡だけ早める。
     * 価格が変わらず全ラベルを反映済みなら、定期確認時以外は計算と更新を省く。
     * 同じ銘柄・小数桁数・数値では、反映済みラベルの文字を再利用する。
     *
     * @param fromMarketContext 描画対象の市場コンテキスト
     * @param fromRightDistance チャート右端から情報欄までの距離
     * @param fromFontFace 情報欄のフォント
     * @param fromTiming 単独描画の計測先。テスター・波動描画内ではNULL。
     */
    void draw(MarketContext &fromMarketContext, const int fromRightDistance, const string &fromFontFace,
            BidAskDrawTiming *fromTiming = NULL, const bool fromTimerCheck = false) {
        if (!this.ownsLabels || this.infoRightDistance != fromRightDistance || this.fontFace != fromFontFace) {
            this.invalidate();
            this.infoRightDistance = fromRightDistance;
            this.fontFace = fromFontFace;
            this.ownsLabels = true;
            if (this.timerChecks) {
                this.lastBidAskLabelCheckTick = GetTickCount64();
            }
        }

        int checkIndex = -1;
        if (!this.timerChecks || fromTimerCheck) {
            ulong currentTick = GetTickCount64();
            if (this.checkDue(currentTick)) {
                this.lastBidAskLabelCheckTick = currentTick;
                checkIndex = this.nextBidAskLabelCheckIndex;
                this.nextBidAskLabelCheckIndex = (checkIndex + 1) % 6;
            }
        }

        MqlTick tick;
        int digits = fromMarketContext.digits;
        double spread = 0.0;

        ulong tickStart = 0;
        if (fromTiming != NULL) {
            tickStart = GetMicrosecondCount();
        }

        bool isSuccess = SymbolInfoTick(fromMarketContext.symbolName, tick);
        if (fromTiming != NULL) {
            fromTiming.tickUs = GetMicrosecondCount() - tickStart;
        }

        bool canReuseTextValues = isSuccess && this.bidAskTextValuesValid
            && this.bidAskTextSymbolName == fromMarketContext.symbolName
            && this.bidAskTextDigits == digits;

        // ポイント値の取得失敗でスプレッドが0になった可能性がある場合は再計算する。
        if (canReuseTextValues && checkIndex < 0
                && this.bidAskTextValues[0] == tick.ask && this.bidAskTextValues[1] == tick.bid
                && (this.bidAskTextValues[2] > 0.0 || tick.ask == tick.bid) && this.allLabelsReady()) {
            if (fromTiming != NULL) {
                fromTiming.skipped = 6;
            }

            return;
        }

        string text = "";

        if (isSuccess) {
            spread = RateUtil::getDiffPips(tick.bid, tick.ask, fromMarketContext);
            text = this.getBidAskValueText(0, tick.ask, digits, canReuseTextValues, fromTiming);
        }

        this.updateBidAskLabel(3, "AskTitle", "A:", 0, 116, clrAqua, checkIndex, fromTiming);
        this.updateBidAskLabel(0, "Ask", text,
            DrawZigZagElliotInfoLayout::getPriceValueRightOffset(), 116, clrAqua, checkIndex, fromTiming, ANCHOR_RIGHT_UPPER);

        text = "";

        if (isSuccess) {
            text = this.getBidAskValueText(1, tick.bid, digits, canReuseTextValues, fromTiming);
        }

        this.updateBidAskLabel(4, "BidTitle", "B:", 0, 146, clrHotPink, checkIndex, fromTiming);
        this.updateBidAskLabel(1, "Bid", text,
            DrawZigZagElliotInfoLayout::getPriceValueRightOffset(), 146, clrHotPink, checkIndex, fromTiming, ANCHOR_RIGHT_UPPER);

        text = "";
        color spreadColor = clrSilver;

        if (isSuccess) {
            text = this.getBidAskValueText(2, spread, 1, canReuseTextValues, fromTiming);
            if (spread > 5.0) {
                spreadColor = clrOrange;
            }
        }

        this.updateBidAskLabel(5, "SpreadTitle", "S:",
            DrawZigZagElliotInfoLayout::getSecondaryTitleLeftOffset(), 116, spreadColor, checkIndex, fromTiming);
        this.updateBidAskLabel(2, "Spread", text,
            DrawZigZagElliotInfoLayout::getSecondaryValueLeftOffset(), 116, spreadColor, checkIndex, fromTiming);

        if (checkIndex >= 0 && this.remainingRepairChecks > 0) {
            this.remainingRepairChecks--;
        }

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
    /** 価格更新と定期確認の実行元を分ける場合true。 */
    bool timerChecks;

    /** 気配ラベルを描画し、終了時の削除が必要な場合true。 */
    bool ownsLabels;

    /** チャート右端から情報欄までの距離。 */
    int infoRightDistance;

    /** 情報欄のフォント。 */
    string fontFace;

    /** Ask・Bid・Spreadラベルの初期設定および文字・色反映が成功した場合true。 */
    bool bidAskLabelReady[6];

    /** 最後にレートラベルを定期確認した時刻（ミリ秒）。 */
    ulong lastBidAskLabelCheckTick;

    /** 次回の定期確認対象。値3件、項目名3件を巡回する。 */
    int nextBidAskLabelCheckIndex;

    /** 欠落検出後、短い間隔で確認する残りのラベル数。 */
    int remainingRepairChecks;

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
     * 波動再描画時の一括削除から気配ラベルを除くための専用接頭辞を返す。
     */
    string getPrefix() {
        return Constant::PREFIX_FIXED + "ZigZagElliotBidAsk-";
    }

    /**
     * 平常時は10秒、欠落の復旧中は1秒間隔で次のラベルを確認する。
     */
    bool checkDue(const ulong fromNow) {
        ulong interval = 10000;
        if (this.remainingRepairChecks > 0) {
            interval = 1000;
        }

        return this.lastBidAskLabelCheckTick == 0 || fromNow < this.lastBidAskLabelCheckTick
            || fromNow - this.lastBidAskLabelCheckTick >= interval;
    }

    /**
     * 未作成・再設定待ち・書き込み失敗のラベルがない場合だけ更新を省略できる。
     */
    bool allLabelsReady() {
        for (int i = 0; i < 6; i++) {
            if (!this.bidAskLabelReady[i]) {
                return false;
            }
        }

        return true;
    }

    /**
     * 数値が同じ反映済みレートラベルは、文字列へ再変換せずに再利用する。
     *
     * @param fromIndex Ask・Bid・Spreadの値0～2に対応するキャッシュ番号。
     * @param fromValue 表示する数値。
     * @param fromDigits 表示する小数桁数。
     * @param fromCanReuse 同じ銘柄・小数桁数の数値を保持している場合true。
     * @param fromTiming 単独描画の計測先。
     * @return 今回反映する表示文字。
     */
    string getBidAskValueText(int fromIndex, double fromValue, int fromDigits, bool fromCanReuse,
            BidAskDrawTiming *fromTiming) {
        if (fromCanReuse && this.bidAskLabelReady[fromIndex]
            && this.bidAskTextValues[fromIndex] == fromValue) {
            if (fromTiming != NULL) {
                fromTiming.textHits++;
            }

            return this.bidAskLabelTexts[fromIndex];
        }

        if (fromTiming == NULL) {
            return DoubleToString(fromValue, fromDigits);
        }

        ulong start = GetMicrosecondCount();
        string text = DoubleToString(fromValue, fromDigits);
        fromTiming.textUs += GetMicrosecondCount() - start;

        return text;
    }

    /**
     * レートラベルを再利用し、表示文字と色をそれぞれ変更時だけ更新する。
     *
     * 全体再描画時にもラベルを保持し、手動削除時は対象の定期確認で固定設定ごと復元する。
     * 設定に失敗した場合はキャッシュを確定せず、次回描画で再試行する。
     *
     * @param fromIndex Ask・Bid・Spreadの値0～2・項目名3～5に対応するキャッシュ番号
     * @param fromObjectName 共通接頭辞を除いたラベル名
     * @param fromText 表示文字
     * @param fromX 情報欄左端からのX位置
     * @param fromY Y座標
     * @param fromColor 表示色
     * @param fromCheckIndex 定期確認するラベル番号。対象なしの場合は-1。
     * @param fromTiming 単独描画の計測先。
     * @param fromAnchor 左揃え・右揃えの基準点
     */
    void updateBidAskLabel(
        int fromIndex,
        string fromObjectName,
        string fromText,
        int fromX,
        int fromY,
        color fromColor,
        int fromCheckIndex,
        BidAskDrawTiming *fromTiming,
        ENUM_ANCHOR_POINT fromAnchor = ANCHOR_LEFT_UPPER
    ) {
        string objectName = this.getPrefix() + fromObjectName;

        if (!this.bidAskLabelReady[fromIndex] || fromCheckIndex == fromIndex) {
            ulong start = 0;
            if (fromTiming != NULL) {
                start = GetMicrosecondCount();
            }

            bool found = ObjectFind(0, objectName) >= 0;
            if (fromTiming != NULL) {
                fromTiming.findUs += GetMicrosecondCount() - start;
                fromTiming.finds++;
            }

            if (!found) {
                if (this.bidAskLabelReady[fromIndex] && this.remainingRepairChecks == 0) {
                    this.remainingRepairChecks = 6;
                }

                this.bidAskLabelReady[fromIndex] = false;
                if (fromTiming != NULL) {
                    start = GetMicrosecondCount();
                }

                DrawLayerOrder::invalidate(frontBidAsk);
                bool created = ObjectCreate(0, objectName, OBJ_LABEL, 0, 0, 0);
                if (fromTiming != NULL) {
                    fromTiming.createUs += GetMicrosecondCount() - start;
                    fromTiming.creates++;
                }

                if (!created) {
                    return;
                }
            }
        }

        if (this.bidAskLabelReady[fromIndex] && this.bidAskLabelColors[fromIndex] == fromColor
                && this.bidAskLabelTexts[fromIndex] == fromText) {
            if (fromTiming != NULL) {
                fromTiming.skipped++;
            }

            return;
        }

        ulong setStart = 0;
        if (fromTiming != NULL) {
            setStart = GetMicrosecondCount();
        }

        bool applied = this.applyProperties(fromIndex, objectName, fromText, fromX, fromY, fromColor, fromAnchor);
        if (fromTiming != NULL) {
            fromTiming.setUs += GetMicrosecondCount() - setStart;
        }

        this.bidAskLabelReady[fromIndex] = applied;
        if (applied) {
            this.bidAskLabelTexts[fromIndex] = fromText;
            this.bidAskLabelColors[fromIndex] = fromColor;
        }
    }

    /**
     * 固定設定と差分の色・文字を反映する。失敗した場合も呼出側で所要時間を集計する。
     */
    bool applyProperties(const int fromIndex, const string &fromName, const string &fromText, const int fromX,
            const int fromY, const color fromColor, const ENUM_ANCHOR_POINT fromAnchor) {
        bool initializeProperties = !this.bidAskLabelReady[fromIndex];
        if (initializeProperties) {
            if (!ObjectSetInteger(0, fromName, OBJPROP_CORNER, CORNER_RIGHT_UPPER)
                    || !ObjectSetInteger(0, fromName, OBJPROP_ANCHOR, fromAnchor)
                    || !ObjectSetString(0, fromName, OBJPROP_FONT, this.fontFace)
                    || !ObjectSetInteger(0, fromName, OBJPROP_FONTSIZE, 20)
                    || !ObjectSetInteger(0, fromName, OBJPROP_XDISTANCE,
                        DrawZigZagElliotInfoLayout::getXDistance(this.infoRightDistance, fromX))
                    || !ObjectSetInteger(0, fromName, OBJPROP_YDISTANCE, fromY)) {
                return false;
            }
        }

        if (initializeProperties || this.bidAskLabelColors[fromIndex] != fromColor) {
            if (!ObjectSetInteger(0, fromName, OBJPROP_COLOR, fromColor)) {
                return false;
            }
        }

        if (initializeProperties || this.bidAskLabelTexts[fromIndex] != fromText) {
            if (!ObjectSetString(0, fromName, OBJPROP_TEXT, fromText)) {
                return false;
            }
        }

        return true;
    }
};

#endif // MSTNG_DRAW_BID_ASK_MQH
