//+------------------------------------------------------------------+
//|                                          DrawTodayRangeLines.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_TODAY_RANGE_LINES_MQH
#define MSTNG_DRAW_TODAY_RANGE_LINES_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Cache\DrawChartActivity.mqh>
#include <Mstng\Draw\Cache\DrawLayerOrder.mqh>
#include <Mstng\Util\RateUtil.mqh>
#include <Mstng\Util\TodayRate.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 当日高値または安値の水平線と短いラベルに反映済みの状態。
 */
struct TodayRangeLineState {
    /** 線・ラベルの固定属性を反映済みの場合true。 */
    bool ready;

    /** サーバー日足の開始時刻。 */
    datetime start;

    /** H/Lを置いたチャート足の開始時刻。 */
    datetime labelTime;

    /** 水平線の価格。 */
    double price;

    /** 線とラベルに共通の説明。 */
    string tooltip;

    /**
     * 日足開始時刻または水平線の価格が変わったか。
     */
    bool needsLineMove(const datetime fromStart, const double fromPrice) const {
        return this.start != fromStart || this.price != fromPrice;
    }

    /**
     * ラベルの時刻または価格が変わったか。
     */
    bool needsLabelMove(const datetime fromLabelTime, const double fromPrice) const {
        return this.labelTime != fromLabelTime || this.price != fromPrice;
    }

    /**
     * 線・ラベルがともに描画済みで移動も不要か。
     */
    bool matches(const datetime fromStart, const datetime fromLabelTime, const double fromPrice) const {
        return this.ready && !this.needsLineMove(fromStart, fromPrice)
            && !this.needsLabelMove(fromLabelTime, fromPrice);
    }

    /**
     * すべての描画要求が成功した時点で反映済みの値を保存する。
     */
    void remember(const datetime fromStart, const datetime fromLabelTime, const double fromPrice,
            const string fromTooltip) {
        this.start = fromStart;
        this.labelTime = fromLabelTime;
        this.price = fromPrice;
        this.tooltip = fromTooltip;
    }
};

/**
 * 当日D1の開始位置から右へ高値・安値を描く。
 * 情報欄と同じ固定接頭辞のため、終了時はDrawInfoLabelsと一緒に削除される。
 */
class DrawTodayRangeLines {
public:
    /**
     * 初回は表示対象外の時間足でも旧表示を回収する。
     */
    DrawTodayRangeLines() {
        this.reset();
        this.cleared = false;
    }

    /**
     * 情報欄が一括削除された後に描画履歴を破棄する。
     */
    void reset() {
        this.high.ready = false;
        this.low.ready = false;
        this.dayStart = 0;
        this.daySymbol = "";
        this.cleared = true;
        this.nextCheck = 0;
        this.checkDeferred = false;
        this.checkIndex = 0;
    }

    /**
     * 日足の高安は再取得せず、右上の表示に採用したBidと価格を使用する。
     * @param fromServerTime 分析時のサーバー時刻。遅延描画時の新旧日足の混在を防ぐ。
     */
    void draw(MarketContext &fromMarket, const TodayRate &fromRate, const datetime fromServerTime) {
        const bool enabled = true;
        if (!enabled || !this.supports(fromMarket.timeFrame)
                || !this.validPrice(fromRate.high) || !this.validPrice(fromRate.low)
                || fromRate.high < fromRate.low) {
            this.hide();
            return;
        }

        double pipSize = RateUtil::pipsToPrice(1.0, fromMarket);
        datetime start = this.resolveDayStart(fromMarket.symbolName, fromServerTime);
        int seconds = PeriodSeconds(fromMarket.timeFrame);
        if (pipSize <= 0.0 || start <= 0 || seconds <= 0 || fromServerTime < start
                || fromServerTime >= start + PeriodSeconds(PERIOD_D1)) {
            this.hide();
            return;
        }

        this.cleared = false;
        datetime labelTime = fromServerTime - (fromServerTime - start) % seconds;
        this.checkMissing();
        bool sameValues = this.high.ready && this.low.ready && this.high.price == fromRate.high
            && this.low.price == fromRate.low && this.lastBid == fromRate.bid && this.lastPip == pipSize
            && this.highText == fromRate.highLabel && this.lowText == fromRate.lowLabel;
        if (sameValues && this.high.matches(start, labelTime, fromRate.high)
                && this.low.matches(start, labelTime, fromRate.low)) {
            return;
        }

        this.lastBid = fromRate.bid;
        this.lastPip = pipSize;
        this.highText = fromRate.highLabel;
        this.lowText = fromRate.lowLabel;

        ulong started = GetMicrosecondCount();
        string highTip = this.high.tooltip;
        string lowTip = this.low.tooltip;
        if (!sameValues) {
            string range = DoubleToString((fromRate.high - fromRate.low) / pipSize, 1);
            highTip = this.tooltip("当日高値 H", fromRate.highLabel, fromRate.high, fromRate.bid, range, pipSize);
            lowTip = this.tooltip("当日安値 L", fromRate.lowLabel, fromRate.low, fromRate.bid, range, pipSize);
        }

        this.high.ready = this.apply(this.high, "H", clrLightSkyBlue, ANCHOR_RIGHT_LOWER,
            start, labelTime, fromRate.high, highTip);
        this.low.ready = this.apply(this.low, "L", clrLightPink, ANCHOR_RIGHT_UPPER,
            start, labelTime, fromRate.low, lowTip);
        DrawWorkload::recordStatus(todayApplyUs, todayApplyMaxUs, GetMicrosecondCount() - started);
    }

private:
    /** 取得済みの日足始値時刻。 */
    datetime dayStart;

    /** 日足を取得した銘柄。 */
    string daySymbol;

    /** 日足を再確認するサーバー時刻。 */
    datetime dayRefresh;

    /** 前回のツールチップ計算に使ったBid。 */
    double lastBid;

    /** 前回の1pipの価格差。 */
    double lastPip;

    /** 表示桁数を含む高値文字列。 */
    string highText;

    /** 表示桁数を含む安値文字列。 */
    string lowText;

    /** 高値の描画履歴。 */
    TodayRangeLineState high;

    /** 安値の描画履歴。 */
    TodayRangeLineState low;

    /** 非表示中の一括削除の繰り返しを防ぐ。 */
    bool cleared;

    /** 次に消失を確認する単調増加時刻。 */
    ulong nextCheck;

    /** 同期取得が遅れた回に見送った存在確認を次回優先する。 */
    bool checkDeferred;

    /** 線と文字を一つずつ確認する位置。 */
    int checkIndex;

    /**
     * 同一銘柄・日足内の始値時刻を再利用する。履歴の更新も1分ごとに確認する。
     */
    datetime resolveDayStart(const string fromSymbol, const datetime fromTime) {
        if (this.dayStart <= 0 || this.daySymbol != fromSymbol || fromTime < this.dayStart
                || fromTime >= this.dayStart + PeriodSeconds(PERIOD_D1) || fromTime >= this.dayRefresh) {
            ulong started = GetMicrosecondCount();
            this.dayStart = iTime(fromSymbol, PERIOD_D1, 0);
            DrawWorkload::recordStatus(todayStartUs, todayStartMaxUs, GetMicrosecondCount() - started);
            this.daySymbol = fromSymbol;
            this.dayRefresh = fromTime + 60;
        }

        return this.dayStart;
    }

    /**
     * 当日内の値動きを確認する時間足だけを対象とする。
     */
    bool supports(const ENUM_TIMEFRAMES fromFrame) {
        return fromFrame == PERIOD_M1 || fromFrame == PERIOD_M5 || fromFrame == PERIOD_M15
            || fromFrame == PERIOD_M30 || fromFrame == PERIOD_H1 || fromFrame == PERIOD_H4;
    }

    /**
     * 未取得の価格を水平線や距離に使用しない。
     */
    bool validPrice(const double fromPrice) {
        return MathIsValidNumber(fromPrice) && fromPrice > 0.0 && fromPrice != EMPTY_VALUE;
    }

    /**
     * 当日線だけを消すための専用接頭辞を返す。
     */
    string prefix() {
        return Constant::PREFIX_FIXED + "ZigZagElliotInfoDayRange";
    }

    /**
     * 対象外または日足の取得待ちでは前回の高安を残さない。
     */
    void hide() {
        if (!this.cleared && ObjectsDeleteAll(0, this.prefix(), 0, -1) >= 0) {
            this.reset();
        }
    }

    /**
     * Bidとの差は方向を問わず距離で表示する。
     */
    string tooltip(const string fromTitle, const string fromPriceLabel, const double fromPrice,
            const double fromBid, const string fromRange, const double fromPipSize) {
        string distance = "-";
        if (this.validPrice(fromBid)) {
            distance = DoubleToString(MathAbs(fromPrice - fromBid) / fromPipSize, 1) + " pips";
        }

        return fromTitle + "\n価格 " + fromPriceLabel + "\n現在値差（Bid） " + distance
            + "\n当日値幅 " + fromRange + " pips";
    }

    /**
     * 通常描画では同期照会を分散し、手動削除された組だけを再設定する。
     */
    void checkMissing() {
        if (Util::isStrategyTester()) {
            return;
        }

        ulong now = GetTickCount64();
        if (!this.checkDeferred && now < this.nextCheck) {
            return;
        }

        // 背面はさらに20秒待つ。前面復帰時と前回の時間切れ後は通常の期限で照合する。
        if (!this.checkDeferred && this.nextCheck > 0 && now - this.nextCheck < 20000
                && DrawChartActivity::isBackground()) {
            return;
        }

        // 同じタイマーで同期取得が重なった時だけ、確認位置を進めず1回見送る。
        if (!this.checkDeferred && DrawSyncTiming::waitReached(20000)) {
            this.checkDeferred = true;
            DrawSyncTiming::recordSyncDeferral();

            return;
        }

        this.checkDeferred = false;
        this.nextCheck = now + 10000;
        int index = this.checkIndex;
        this.checkIndex = (index + 1) % 4;
        string suffix = "";
        if (index % 2 == 1) {
            suffix = "Label";
        }

        ulong started = GetMicrosecondCount();
        if (index < 2) {
            if (this.high.ready && DrawSyncTiming::findObject(0, this.prefix() + "H" + suffix) < 0) {
                this.high.ready = false;
            }
        } else if (this.low.ready && DrawSyncTiming::findObject(0, this.prefix() + "L" + suffix) < 0) {
            this.low.ready = false;
        }

        DrawWorkload::recordStatus(todayCheckUs, todayCheckMaxUs, GetMicrosecondCount() - started);
    }

    /**
     * 日足更新と価格変更時だけ線を移動する。Bidの変化だけなら説明だけを更新する。
     * 更新失敗時は次回に固定属性から再設定する。
     */
    bool apply(TodayRangeLineState &fromState, const string fromMark, const color fromColor,
            const ENUM_ANCHOR_POINT fromAnchor, const datetime fromStart, const datetime fromLabelTime,
            const double fromPrice, const string fromTooltip) {
        string line = this.prefix() + fromMark;
        string label = line + "Label";
        datetime end = fromStart + PeriodSeconds(PERIOD_D1);
        if (!fromState.ready) {
            DrawLayerOrder::invalidate(frontToday);
            if (!ObjectCreate(0, line, OBJ_TREND, 0, fromStart, fromPrice, end, fromPrice)
                    || !this.configure(line, fromColor)
                    || !ObjectSetInteger(0, line, OBJPROP_RAY_LEFT, false)
                    || !ObjectSetInteger(0, line, OBJPROP_RAY_RIGHT, true)
                    || !ObjectSetInteger(0, line, OBJPROP_STYLE, STYLE_DASH)
                    || !ObjectSetInteger(0, line, OBJPROP_WIDTH, 1)
                    || !ObjectCreate(0, label, OBJ_TEXT, 0, fromLabelTime, fromPrice)
                    || !this.configure(label, fromColor)
                    || !ObjectSetInteger(0, label, OBJPROP_ANCHOR, fromAnchor)
                    || !ObjectSetInteger(0, label, OBJPROP_FONTSIZE, 9)
                    || !ObjectSetString(0, label, OBJPROP_TEXT, fromMark)) {
                return false;
            }
        } else {
            if (fromState.needsLineMove(fromStart, fromPrice)) {
                if (!ObjectMove(0, line, 0, fromStart, fromPrice)
                        || !ObjectMove(0, line, 1, end, fromPrice)) {
                    return false;
                }
            }

            if (fromState.needsLabelMove(fromLabelTime, fromPrice)) {
                if (!ObjectMove(0, label, 0, fromLabelTime, fromPrice)) {
                    return false;
                }
            }
        }

        if (!fromState.ready || fromState.tooltip != fromTooltip) {
            if (!ObjectSetString(0, line, OBJPROP_TOOLTIP, fromTooltip)
                    || !ObjectSetString(0, label, OBJPROP_TOOLTIP, fromTooltip)) {
                return false;
            }
        }

        fromState.remember(fromStart, fromLabelTime, fromPrice, fromTooltip);

        return true;
    }

    /**
     * 線とH/Lを背景に描画し、ドラッグによる移動を禁止する。
     */
    bool configure(const string fromName, const color fromColor) {
        return ObjectSetInteger(0, fromName, OBJPROP_COLOR, fromColor)
            && ObjectSetInteger(0, fromName, OBJPROP_BACK, true)
            && ObjectSetInteger(0, fromName, OBJPROP_SELECTABLE, false)
            && ObjectSetInteger(0, fromName, OBJPROP_HIDDEN, true);
    }
};

#endif // MSTNG_DRAW_TODAY_RANGE_LINES_MQH
