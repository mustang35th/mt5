//+------------------------------------------------------------------+
//|                                                   DrawBidAsk.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_BID_ASK_MQH
#define MSTNG_DRAW_BID_ASK_MQH

#include <Mstng\Common\DrawSyncPolicy.mqh>
#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Cache\DrawAuditBudget.mqh>
#include <Mstng\Draw\Cache\DrawChartActivity.mqh>
#include <Mstng\Draw\Cache\DrawLayerOrder.mqh>
#include <Mstng\Draw\Cache\DrawObjectAuditSchedule.mqh>
#include <Mstng\Draw\Info\BidAskDrawTiming.mqh>
#include <Mstng\Draw\Info\DrawZigZagElliotInfoLayout.mqh>
#include <Mstng\Util\RateUtil.mqh>

/**
 * 気配ラベルごとの最終反映状態。
 */
struct BidAskLabelState {
    /** 削除通知と照合する反映済みラベル名。 */
    string objectName;

    /** Ask・Bid・Spreadラベルの初期設定および文字・色反映が成功した場合true。 */
    bool ready;

    /** Ask・Bid・Spreadラベルへ最後に反映した文字。 */
    string text;

    /** Ask・Bid・Spreadラベルへ最後に反映した色。 */
    color drawColor;
};

/**
 * 気配ラベルの文字生成元となる価格とスプレッド。
 */
struct BidAskSnapshot {
    /** Ask価格。 */
    double ask;

    /** Bid価格。 */
    double bid;

    /** スプレッド（pips）。 */
    double spread;
};

/**
 * 前回の取得に成功した気配の再利用条件。
 */
struct BidAskTextCache {
    /** 直前の価格取得が成功した場合true。 */
    bool valid;

    /** 取得した銘柄名。 */
    string symbolName;

    /** 価格の小数桁数。 */
    int digits;

    /** 文字生成に使用した数値。 */
    BidAskSnapshot values;
};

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
        this.textCache.valid = false;

        for (int i = 0; i < 6; i++) {
            this.labels[i].ready = false;
            this.labels[i].text = "";
            this.labels[i].drawColor = clrNONE;
        }
    }

    /**
     * ラベル削除時や情報欄の移動時に固定設定の再反映を予約する。
     */
    void invalidate() {
        for (int i = 0; i < 6; i++) {
            this.labels[i].ready = false;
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
     * 初回描画後に未反映のラベルがある場合、または定期確認の期限にタイマーで更新する。
     */
    bool isTimerCheckDue() {
        return this.timerChecks && this.ownsLabels && (!this.allLabelsReady() || this.checkDue(GetTickCount64()));
    }

    /**
     * 削除されたラベルだけ次の価格更新またはタイマーで復元する。
     */
    void noticeDeletion(const string fromName) {
        if (!this.ownsLabels) {
            return;
        }

        for (int i = 0; i < 6; i++) {
            if (this.labels[i].objectName == fromName) {
                this.labels[i].ready = false;

                return;
            }
        }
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

        int checkIndex = this.nextCheckIndex(fromTimerCheck);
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

        bool canReuseTextValues = isSuccess && this.textCache.valid
            && this.textCache.symbolName == fromMarketContext.symbolName
            && this.textCache.digits == digits;

        // ポイント値の取得失敗でスプレッドが0になった可能性がある場合は再計算する。
        if (canReuseTextValues && checkIndex < 0
                && this.textCache.values.ask == tick.ask && this.textCache.values.bid == tick.bid
                && (this.textCache.values.spread > 0.0 || tick.ask == tick.bid) && this.allLabelsReady()) {
            if (fromTiming != NULL) {
                fromTiming.skipped = 6;
            }

            return;
        }

        if (isSuccess) {
            spread = RateUtil::getDiffPips(tick.bid, tick.ask, fromMarketContext);
        }

        this.drawQuoteLabels(tick, spread, digits, isSuccess, canReuseTextValues, checkIndex, fromTiming);

        if (checkIndex >= 0 && this.remainingRepairChecks > 0) {
            this.remainingRepairChecks--;
        }

        this.textCache.valid = isSuccess;
        if (isSuccess) {
            this.textCache.symbolName = fromMarketContext.symbolName;
            this.textCache.digits = digits;
            this.textCache.values.ask = tick.ask;
            this.textCache.values.bid = tick.bid;
            this.textCache.values.spread = spread;
        }
    }

private:
    /** 直前の気配の文字生成条件。 */
    BidAskTextCache textCache;

    /** 気配ラベルごとの最終反映状態。 */
    BidAskLabelState labels[6];

    /** 価格更新と定期確認の実行元を分ける場合true。 */
    bool timerChecks;

    /** 気配ラベルを描画し、終了時の削除が必要な場合true。 */
    bool ownsLabels;

    /** チャート右端から情報欄までの距離。 */
    int infoRightDistance;

    /** 情報欄のフォント。 */
    string fontFace;

    /** 最後にレートラベルを定期確認した時刻（ミリ秒）。 */
    ulong lastBidAskLabelCheckTick;

    /** 次回の定期確認対象。値3件、項目名3件を巡回する。 */
    int nextBidAskLabelCheckIndex;

    /** 欠落検出後、短い間隔で確認する残りのラベル数。 */
    int remainingRepairChecks;

    /** 通常の定期確認だけに適用する待ち時間制限。 */
    DrawAuditBudget auditBudget;

    /**
     * 今回の存在確認対象を選び、確認が不要な場合は-1を返す。
     */
    int nextCheckIndex(const bool fromTimerCheck) {
        int checkIndex = -1;
        if (!this.timerChecks || fromTimerCheck) {
            ulong currentTick = GetTickCount64();
            if (this.checkDue(currentTick) && (!this.timerChecks || this.remainingRepairChecks > 0
                || this.auditBudget.allow(currentTick, auditOtherDeferred))) {
                this.lastBidAskLabelCheckTick = currentTick;
                checkIndex = this.nextBidAskLabelCheckIndex;
                this.nextBidAskLabelCheckIndex = (checkIndex + 1) % 6;
            }
        }

        return checkIndex;
    }

    /**
     * Ask・Bid・スプレッドをタイトルと値の順に差分反映する。
     */
    void drawQuoteLabels(const MqlTick &fromTick, const double fromSpread, const int fromDigits, const bool fromIsSuccess,
            const bool fromCanReuseTextValues, const int fromCheckIndex, BidAskDrawTiming *fromTiming) {
        string text = "";

        if (fromIsSuccess) {
            text = this.getBidAskValueText(0, fromTick.ask, this.textCache.values.ask, fromDigits, fromCanReuseTextValues, fromTiming);
        }

        this.updateBidAskLabel(3, "AskTitle", "A:", 0, 116, clrAqua, fromCheckIndex, fromTiming);
        this.updateBidAskLabel(0, "Ask", text,
            DrawZigZagElliotInfoLayout::getPriceValueRightOffset(), 116, clrAqua, fromCheckIndex, fromTiming, ANCHOR_RIGHT_UPPER);

        text = "";

        if (fromIsSuccess) {
            text = this.getBidAskValueText(1, fromTick.bid, this.textCache.values.bid, fromDigits, fromCanReuseTextValues, fromTiming);
        }

        this.updateBidAskLabel(4, "BidTitle", "B:", 0, 146, clrHotPink, fromCheckIndex, fromTiming);
        this.updateBidAskLabel(1, "Bid", text,
            DrawZigZagElliotInfoLayout::getPriceValueRightOffset(), 146, clrHotPink, fromCheckIndex, fromTiming, ANCHOR_RIGHT_UPPER);

        text = "";
        color spreadColor = clrSilver;

        if (fromIsSuccess) {
            text = this.getBidAskValueText(2, fromSpread, this.textCache.values.spread, 1, fromCanReuseTextValues, fromTiming);
            if (fromSpread > 5.0) {
                spreadColor = clrOrange;
            }
        }

        this.updateBidAskLabel(5, "SpreadTitle", "S:",
            DrawZigZagElliotInfoLayout::getSecondaryTitleLeftOffset(), 116, spreadColor, fromCheckIndex, fromTiming);
        this.updateBidAskLabel(2, "Spread", text,
            DrawZigZagElliotInfoLayout::getSecondaryValueLeftOffset(), 116, spreadColor, fromCheckIndex, fromTiming);
    }

    /**
     * 波動再描画時の一括削除から気配ラベルを除くための専用接頭辞を返す。
     */
    string getPrefix() {
        return Constant::PREFIX_FIXED + "ZigZagElliotBidAsk-";
    }

    /**
     * 削除通知がある場合は前面30秒・背面120秒で補完し、欠落復旧中は1秒間隔で巡回する。
     */
    bool checkDue(const ulong fromNow) {
        ulong interval = 10000;
        if (this.remainingRepairChecks > 0) {
            interval = 1000;
        } else if (this.timerChecks) {
            bool background = DrawChartActivity::behind() || DrawChartActivity::minimized();
            if (DrawObjectAuditSchedule::hasDeleteEvents()) {
                interval = 30000;
                if (background) {
                    interval = 120000;
                }
            } else if (background) {
                interval = 30000;
            }
        }

        if (this.timerChecks && this.remainingRepairChecks == 0) {
            return DrawSyncPolicy::auditDue(fromNow, this.lastBidAskLabelCheckTick, interval, 3);
        }

        return this.lastBidAskLabelCheckTick == 0 || fromNow < this.lastBidAskLabelCheckTick
            || fromNow - this.lastBidAskLabelCheckTick >= interval;
    }

    /**
     * 未作成・再設定待ち・書き込み失敗のラベルがない場合だけ更新を省略できる。
     */
    bool allLabelsReady() {
        for (int i = 0; i < 6; i++) {
            if (!this.labels[i].ready) {
                return false;
            }
        }

        return true;
    }

    /**
     * 数値が同じ反映済みレートラベルは、文字列へ再変換せずに再利用する。
     *
     * @param fromIndex Ask・Bid・Spreadの値0～2に対応するキャッシュ番号。
     * @param fromPrevious 前回の文字生成に使用した値。
     * @param fromValue 表示する数値。
     * @param fromDigits 表示する小数桁数。
     * @param fromCanReuse 同じ銘柄・小数桁数の数値を保持している場合true。
     * @param fromTiming 単独描画の計測先。
     * @return 今回反映する表示文字。
     */
    string getBidAskValueText(const int fromIndex, const double fromValue, const double fromPrevious,
            const int fromDigits, const bool fromCanReuse,
            BidAskDrawTiming *fromTiming) {
        if (fromCanReuse && this.labels[fromIndex].ready
            && fromPrevious == fromValue) {
            if (fromTiming != NULL) {
                fromTiming.textHits++;
            }

            return this.labels[fromIndex].text;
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

        if (!this.labels[fromIndex].ready || fromCheckIndex == fromIndex) {
            ulong start = 0;
            if (fromTiming != NULL) {
                start = GetMicrosecondCount();
            }

            bool periodic = this.timerChecks && this.labels[fromIndex].ready && this.remainingRepairChecks == 0;
            bool found = DrawAuditBudget::find(0, objectName, periodic) >= 0;
            if (fromTiming != NULL) {
                fromTiming.findUs += GetMicrosecondCount() - start;
                fromTiming.finds++;
            }

            if (!found) {
                if (this.labels[fromIndex].ready && this.remainingRepairChecks == 0) {
                    this.remainingRepairChecks = 6;
                }

                this.labels[fromIndex].ready = false;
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

        if (this.labels[fromIndex].ready && this.labels[fromIndex].drawColor == fromColor
                && this.labels[fromIndex].text == fromText) {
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

        this.labels[fromIndex].ready = applied;
        if (applied) {
            this.labels[fromIndex].objectName = objectName;
            this.labels[fromIndex].text = fromText;
            this.labels[fromIndex].drawColor = fromColor;
        }
    }

    /**
     * 固定設定と差分の色・文字を反映する。失敗した場合も呼出側で所要時間を集計する。
     */
    bool applyProperties(const int fromIndex, const string &fromName, const string &fromText, const int fromX,
            const int fromY, const color fromColor, const ENUM_ANCHOR_POINT fromAnchor) {
        bool initializeProperties = !this.labels[fromIndex].ready;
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

        if (initializeProperties || this.labels[fromIndex].drawColor != fromColor) {
            if (!ObjectSetInteger(0, fromName, OBJPROP_COLOR, fromColor)) {
                return false;
            }
        }

        if (initializeProperties || this.labels[fromIndex].text != fromText) {
            if (!ObjectSetString(0, fromName, OBJPROP_TEXT, fromText)) {
                return false;
            }
        }

        return true;
    }
};

#endif // MSTNG_DRAW_BID_ASK_MQH
