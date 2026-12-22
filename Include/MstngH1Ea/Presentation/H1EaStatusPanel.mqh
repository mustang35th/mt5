//+------------------------------------------------------------------+
//|                                              H1EaStatusPanel.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNGH1EA_PRESENTATION_STATUSPANEL_MQH
#define MSTNGH1EA_PRESENTATION_STATUSPANEL_MQH

#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\Util.mqh>
#include <MstngH1Ea\Presentation\H1EaStatusPanelFormatter.mqh>
#include <MstngH1Ea\Presentation\H1EaStatusPanelLayout.mqh>
#include <MstngH1Ea\Runtime\H1EaClock.mqh>
#include <MstngH1Ea\Runtime\H1EaMonitorState.mqh>

/**
 * 全通貨EAの読取専用パネル。状態コピーだけを描画し、売買・DB処理を呼ばない。
 * 幅があれば14行を2列、狭いチャートではページ分割して全28通貨を確認できる。
 */
class H1EaStatusPanel {
public:
    /**
     * チャートを操作しない未初期化状態を作る。
     */
    H1EaStatusPanel() {
        this.chartId = 0;
        this.objectPrefix = "";
        this.enabled = false;
        this.created = false;
        this.drawFailed = false;
        this.nextRefreshTick = 0;
        this.forceRefresh = true;
    }

    /**
     * 自分が作成したオブジェクトだけを破棄する。
     */
    ~H1EaStatusPanel() { this.clear(); }

    /**
     * 表示設定と固有の名前領域を準備する。非表示Testerではオブジェクトを作らない。
     */
    void initialize(const long fromChartId, const bool fromEnabled) {
        this.chartId = fromChartId;
        this.objectPrefix = "MstngH1EaAllStatus_" + IntegerToString(fromChartId) + "_";
        this.enabled = fromEnabled;
        this.logger.setSymbolNameAndTimeFrame(_Symbol, PERIOD_H1);
        this.logger.setLevel(LOG_INFO);
        this.layout.page = 0;
        this.nextRefreshTick = 0;
        this.forceRefresh = true;

        if (this.canDraw()) {
            this.clear();
        }
    }

    /**
     * 表示更新が必要かを確認する。Tickごとの状態集計を避ける。
     */
    bool isRefreshDue() {
        return this.canDraw() && (this.forceRefresh || H1EaClock::milliseconds() >= this.nextRefreshTick);
    }

    /**
     * チャート変更と自分のページボタンだけを扱う。売買操作は行わない。
     */
    void onChartEvent(const int fromId, const string fromObjectName) {
        if (!this.canDraw()) {
            return;
        }

        if (fromId == CHARTEVENT_CHART_CHANGE) {
            this.forceRefresh = true;
        } else if (fromId == CHARTEVENT_OBJECT_CLICK) {
            if (fromObjectName == this.objectPrefix + "Previous") {
                this.layout.page = (this.layout.page + this.layout.pageCount - 1) % this.layout.pageCount;
            } else if (fromObjectName == this.objectPrefix + "Next") {
                this.layout.page = (this.layout.page + 1) % this.layout.pageCount;
            } else {
                return;
            }

            ObjectSetInteger(this.chartId, fromObjectName, OBJPROP_STATE, false);
            this.forceRefresh = true;
        }
    }

    /**
     * 通常60秒に1度、差分だけを描画する。操作時の再描画で定期期限を延長しない。
     * 生成失敗は売買処理へ伝播させない。
     */
    bool draw(H1EaMonitorState &fromState) {
        if (!this.canDraw()) {
            return true;
        }

        ulong now = H1EaClock::milliseconds();
        if (now >= this.nextRefreshTick) {
            this.nextRefreshTick = now + 60000;
        }
        this.forceRefresh = false;

        int chartWidth = (int)ChartGetInteger(this.chartId, CHART_WIDTH_IN_PIXELS);
        int chartHeight = (int)ChartGetInteger(this.chartId, CHART_HEIGHT_IN_PIXELS, 0);
        if (this.layout.update(chartWidth, chartHeight, fromState.symbolCount)) {
            this.clear();
        }

        if (!this.created && !this.create()) {
            return this.reportFailure();
        }

        bool changed = false;
        bool ok = true;
        string mode = "通常";
        if (fromState.beforeTradeStart) {
            mode = "売買開始前";
        }
        string timing = IntegerToString(fromState.timerSeconds) + "s";
        if (fromState.beforeTradeStart && fromState.fastWarmup && fromState.timerSeconds == 0) {
            timing = "Tick / 1時間";
        }
        string title = "H1 EA ALL  |  " + fromState.sourceMode + "  |  " + mode + "  " + timing;
        if (this.layout.compact) {
            title = "H1 EA ALL";
        }
        string titleTip = "Session: " + fromState.sessionUid + "\nServer: "
            + TimeToString(fromState.serverTime, TIME_DATE | TIME_SECONDS)
            + "\n稼働は巡回の準備状態です。発注条件の成立を意味しません。";
        ok = this.label(0, title, clrWhite, 16, 18, titleTip, changed) && ok;

        string currency = fromState.accountCurrency;
        if (currency == "") {
            currency = "口座通貨未取得";
        }
        string positionText = "取得待ち";
        if (fromState.floatingProfitKnown) {
            positionText = IntegerToString(fromState.positionCount);
        }
        string profitText = this.formatter.formatFloatingProfit(fromState.floatingProfit,
            fromState.floatingProfitKnown, fromState.currencyDigits);
        string profitSummary = "EA評価損益 " + profitText + " " + currency + " ｜ 保有 " + positionText;
        if (this.layout.compact) {
            profitSummary = "EA評価損益 " + profitText + " " + currency;
        }
        string profitTip = this.formatter.floatingProfitTooltip(fromState.floatingProfit,
            fromState.floatingProfitKnown, fromState.positionCount, currency,
            fromState.currencyDigits, fromState.floatingProfitTime);
        ok = this.label(156, profitSummary,
            this.formatter.floatingProfitColor(fromState.floatingProfit, fromState.floatingProfitKnown, fromState.currencyDigits),
            16, 42, profitTip, changed) && ok;

        string historyText = "履歴準備 ";
        if (fromState.symbolCount > 0 && fromState.historyReadyCount == fromState.symbolCount) {
            historyText = "履歴準備完了 ";
        }
        historyText += IntegerToString(fromState.historyReadyCount) + "/" + IntegerToString(fromState.symbolCount);
        string summary = "稼働 " + IntegerToString(fromState.watchingCount)
            + " / 準備 " + IntegerToString(fromState.preparingCount)
            + " / 停止 " + IntegerToString(fromState.stoppedCount)
            + " / 取引管理 " + IntegerToString(fromState.activeTradeCount);
        if (this.layout.compact) {
            summary = "保有 " + positionText + " ｜ " + historyText;
        }
        ok = this.label(1, summary, clrWhiteSmoke, 16, 64,
            "取引管理数は発注中・決済中・復旧待ちも含む最終確認値です。", changed) && ok;
        string historyLine = historyText;
        if (this.layout.compact) {
            historyLine = "";
        }
        ok = this.label(155, historyLine, clrWhiteSmoke, 16, 86,
            "価格履歴の同期と必要本数を確認した通貨数です。分析成功や売買許可とは別です。", changed) && ok;

        string metrics = "分析ms " + this.formatter.milliseconds(fromState.lastAnalysisMicros) + " / 最大 "
            + this.formatter.milliseconds(fromState.maxAnalysisMicros) + "  Timerms " + this.formatter.milliseconds(fromState.lastTimerMicros)
            + " / " + this.formatter.milliseconds(fromState.maxTimerMicros);
        if (this.layout.compact) {
            metrics = "";
        }
        ok = this.label(2, metrics, clrSilver, 16, 104,
            "分析とTimer処理の実時間。失敗した分析も含みます。\nTimerは描画・定期ログの時間を含みません。", changed) && ok;
        string gaps = "保護間隔ms " + IntegerToString((long)fromState.lastProtectionGapMs) + " / 最大 "
            + IntegerToString((long)fromState.maxProtectionGapMs) + "  Memory " + IntegerToString(fromState.memoryMb) + " MB";
        if (this.layout.compact) {
            gaps = "";
        }
        ok = this.label(3, gaps, clrSilver, 16, 122,
            "全通貨保護の巡回開始間隔。Testerではテスト内時刻です。\n高速準備による意図的な休止は除外します。", changed) && ok;

        int usedLabels = 4;
        if (!this.layout.compact) {
            for (int i = 0; i < this.layout.columns; i++) {
                int left = this.layout.left(i);
                ok = this.label(4 + i * 5, "通貨", clrSilver, left, 144, "", changed) && ok;
                ok = this.label(5 + i * 5, "状態", clrSilver, left + 64, 144, "理由は行のツールチップを参照。", changed) && ok;
                ok = this.label(6 + i * 5, "最終判定H1", clrSilver, left + 142, 144, "サーバー時刻。保存待ちを含む確定済みH1。", changed) && ok;
                ok = this.label(7 + i * 5, "取引(最終確認)", clrSilver, left + 254, 144, "現在値の再照会は行いません。", changed) && ok;
                ok = this.label(8 + i * 5, "評価損益 (" + currency + ")", clrSilver,
                    left + 564, 144, profitTip, changed, true) && ok;
            }

            if (this.layout.columns == 1) {
                for (int i = 9; i < 14; i++) {
                    ok = this.label(i, "", clrSilver, 0, 0, "", changed) && ok;
                }
            }

            int slots = this.layout.rows * this.layout.columns;
            for (int i = 0; i < slots; i++) {
                int symbolIndex = this.layout.page * slots + i;
                int left = this.layout.left(i / this.layout.rows);
                int top = this.layout.top(i);
                int offset = 14 + i * 5;
                if (symbolIndex >= fromState.symbolCount) {
                    for (int j = 0; j < 5; j++) {
                        ok = this.label(offset + j, "", clrSilver, 0, 0, "", changed) && ok;
                    }

                    continue;
                }

                H1EaMonitorSymbolState state = fromState.symbols[symbolIndex];
                string tooltip = this.formatter.buildTooltip(state) + "\n"
                    + this.formatter.floatingProfitTooltip(state.floatingProfit, state.floatingProfitKnown,
                        state.positionCount, currency, fromState.currencyDigits, fromState.floatingProfitTime);
                color statusColor = this.formatter.statusColor(state);
                string barText = "-";
                if (state.finalizedBar > 0) {
                    barText = StringSubstr(TimeToString(state.finalizedBar, TIME_DATE | TIME_MINUTES), 5);
                }
                color tradeColor = this.formatter.tradeColor(state);
                ok = this.label(offset, state.symbolName, clrWhiteSmoke, left, top, tooltip, changed) && ok;
                ok = this.label(offset + 1, this.formatter.statusText(state.status), statusColor, left + 64, top, tooltip, changed) && ok;
                ok = this.label(offset + 2, barText, clrSilver, left + 142, top, tooltip, changed) && ok;
                ok = this.label(offset + 3, this.formatter.tradeText(state), tradeColor, left + 254, top, tooltip, changed) && ok;
                ok = this.label(offset + 4,
                    this.formatter.formatFloatingProfit(state.floatingProfit, state.floatingProfitKnown, fromState.currencyDigits),
                    this.formatter.floatingProfitColor(state.floatingProfit, state.floatingProfitKnown, fromState.currencyDigits),
                    left + 564, top, tooltip, changed, true) && ok;
            }

            usedLabels = 14 + slots * 5;
        }

        for (int i = usedLabels; i < 154; i++) {
            ok = this.label(i, "", clrSilver, 0, 0, "", changed) && ok;
        }

        int footer = this.layout.footer();
        int width = this.layout.width();
        int footerX = 90;
        string pageText = IntegerToString(this.layout.page + 1) + " / " + IntegerToString(this.layout.pageCount);
        if (this.layout.compact) {
            footer = 86;
            footerX = 16;
            width = MathMax(100, chartWidth - 24);
            pageText = "目安: 596 x 240 px";
        }
        ok = this.label(154, pageText, clrSilver, footerX, footer, "表示だけのページ切り替えです。全28通貨の巡回は継続します。", changed) && ok;
        ok = ObjectSetInteger(this.chartId, this.objectPrefix + "Background", OBJPROP_XSIZE, width) && ok;
        ok = ObjectSetInteger(this.chartId, this.objectPrefix + "Background", OBJPROP_YSIZE, footer + 12) && ok;
        ok = this.button("Previous", "前", 16, footer, !this.layout.compact) && ok;
        ok = this.button("Next", "次", width - 60, footer, !this.layout.compact) && ok;
        if (!ok) {
            return this.reportFailure();
        }

        this.drawFailed = false;
        if (changed) {
            ChartRedraw(this.chartId);
        }

        return true;
    }

    /**
     * このパネルの名前領域だけを削除する。取引や他の描画は変更しない。
     */
    void clear() {
        if (this.objectPrefix != "" && (!Util::isStrategyTester() || MQLInfoInteger(MQL_VISUAL_MODE))) {
            ObjectsDeleteAll(this.chartId, this.objectPrefix, 0, -1);
        }
        this.created = false;
    }

private:
    /** 表示範囲とページ位置。 */
    H1EaStatusPanelLayout layout;

    /** 色・文字列の統一書式。 */
    H1EaStatusPanelFormatter formatter;

    /** 描画先チャート。 */
    long chartId;

    /** このパネル専用のオブジェクト接頭辞。 */
    string objectPrefix;

    /** inputの表示指定。 */
    bool enabled;

    /** オブジェクト生成済み。 */
    bool created;

    /** 同じ描画失敗ログを繰り返さないための状態。 */
    bool drawFailed;

    /** 次の表示更新時刻。 */
    ulong nextRefreshTick;

    /** ページ・サイズ操作による即時再描画。定期更新の期限とは分ける。 */
    bool forceRefresh;

    /** 描画エラーを記録する既存Logger。 */
    Logger logger;

    /** ラベル文字列の差分キャッシュ。 */
    string lastTexts[157];

    /** ツールチップの差分キャッシュ。 */
    string lastTooltips[157];

    /** 色の差分キャッシュ。 */
    color lastColors[157];

    /** X位置の差分キャッシュ。 */
    int lastX[157];

    /** Y位置の差分キャッシュ。 */
    int lastY[157];

    /** 左揃え・右揃えの差分キャッシュ。 */
    ENUM_ANCHOR_POINT lastAnchors[157];

    /**
     * LIVEまたはビジュアルTesterで、表示指定がある場合だけ描画する。
     */
    bool canDraw() {
        return this.enabled && (!Util::isStrategyTester() || MQLInfoInteger(MQL_VISUAL_MODE));
    }

    /**
     * 自分の描画オブジェクトを生成する。
     */
    bool create() {
        this.clear();

        string background = this.objectPrefix + "Background";
        if (!ObjectCreate(this.chartId, background, OBJ_RECTANGLE_LABEL, 0, 0, 0)
                || !ObjectSetInteger(this.chartId, background, OBJPROP_CORNER, CORNER_LEFT_UPPER)
                || !ObjectSetInteger(this.chartId, background, OBJPROP_XDISTANCE, 12)
                || !ObjectSetInteger(this.chartId, background, OBJPROP_YDISTANCE, 12)
                || !ObjectSetInteger(this.chartId, background, OBJPROP_BGCOLOR, C'18,24,32')
                || !ObjectSetInteger(this.chartId, background, OBJPROP_COLOR, C'65,80,95')
                || !ObjectSetInteger(this.chartId, background, OBJPROP_BORDER_TYPE, BORDER_FLAT)
                || !ObjectSetInteger(this.chartId, background, OBJPROP_SELECTABLE, false)
                || !ObjectSetInteger(this.chartId, background, OBJPROP_HIDDEN, true)) {
            return false;
        }

        for (int i = 0; i < ArraySize(this.lastTexts); i++) {
            string name = this.objectPrefix + "Label" + IntegerToString(i);
            if (!ObjectCreate(this.chartId, name, OBJ_LABEL, 0, 0, 0)
                    || !ObjectSetInteger(this.chartId, name, OBJPROP_CORNER, CORNER_LEFT_UPPER)
                    || !ObjectSetInteger(this.chartId, name, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER)
                    || !ObjectSetInteger(this.chartId, name, OBJPROP_FONTSIZE, 9)
                    || !ObjectSetInteger(this.chartId, name, OBJPROP_SELECTABLE, false)
                    || !ObjectSetInteger(this.chartId, name, OBJPROP_HIDDEN, true)
                    || !ObjectSetString(this.chartId, name, OBJPROP_FONT, "MS Gothic")) {
                return false;
            }

            this.lastTexts[i] = "<UNSET>";
            this.lastTooltips[i] = "<UNSET>";
            this.lastColors[i] = clrNONE;
            this.lastX[i] = -1;
            this.lastY[i] = -1;
            this.lastAnchors[i] = ANCHOR_LEFT_UPPER;
        }

        if (!ObjectCreate(this.chartId, this.objectPrefix + "Previous", OBJ_BUTTON, 0, 0, 0)
                || !ObjectCreate(this.chartId, this.objectPrefix + "Next", OBJ_BUTTON, 0, 0, 0)) {
            return false;
        }

        this.created = true;

        return true;
    }

    /**
     * ラベルの変更箇所だけをキューへ送る。成功した値だけをキャッシュする。
     */
    bool label(const int fromIndex, const string fromText, const color fromColor,
            const int fromX, const int fromY, const string fromTooltip, bool &fromChanged,
            const bool fromRightAligned = false) {
        string name = this.objectPrefix + "Label" + IntegerToString(fromIndex);
        ENUM_ANCHOR_POINT anchor = ANCHOR_LEFT_UPPER;
        if (fromRightAligned) {
            anchor = ANCHOR_RIGHT_UPPER;
        }
        if (this.lastTexts[fromIndex] != fromText || this.lastTooltips[fromIndex] != fromTooltip
                || this.lastColors[fromIndex] != fromColor || this.lastX[fromIndex] != fromX
                || this.lastY[fromIndex] != fromY || this.lastAnchors[fromIndex] != anchor) {
            if (!ObjectSetString(this.chartId, name, OBJPROP_TEXT, fromText)
                    || !ObjectSetString(this.chartId, name, OBJPROP_TOOLTIP, fromTooltip)
                    || !ObjectSetInteger(this.chartId, name, OBJPROP_COLOR, fromColor)
                    || !ObjectSetInteger(this.chartId, name, OBJPROP_ANCHOR, anchor)
                    || !ObjectSetInteger(this.chartId, name, OBJPROP_XDISTANCE, fromX)
                    || !ObjectSetInteger(this.chartId, name, OBJPROP_YDISTANCE, fromY)) {
                return false;
            }

            this.lastTexts[fromIndex] = fromText;
            this.lastTooltips[fromIndex] = fromTooltip;
            this.lastColors[fromIndex] = fromColor;
            this.lastX[fromIndex] = fromX;
            this.lastY[fromIndex] = fromY;
            this.lastAnchors[fromIndex] = anchor;
            fromChanged = true;
        }

        return true;
    }

    /**
     * ページ操作ボタンを配置する。
     */
    bool button(const string fromSuffix, const string fromText, const int fromX, const int fromY, const bool fromVisible) {
        long periods = OBJ_NO_PERIODS;
        if (fromVisible) {
            periods = OBJ_ALL_PERIODS;
        }
        string name = this.objectPrefix + fromSuffix;

        return ObjectSetString(this.chartId, name, OBJPROP_TEXT, fromText)
            && ObjectSetString(this.chartId, name, OBJPROP_FONT, "MS Gothic")
            && ObjectSetInteger(this.chartId, name, OBJPROP_FONTSIZE, 9)
            && ObjectSetInteger(this.chartId, name, OBJPROP_CORNER, CORNER_LEFT_UPPER)
            && ObjectSetInteger(this.chartId, name, OBJPROP_XDISTANCE, fromX)
            && ObjectSetInteger(this.chartId, name, OBJPROP_YDISTANCE, fromY)
            && ObjectSetInteger(this.chartId, name, OBJPROP_XSIZE, 56)
            && ObjectSetInteger(this.chartId, name, OBJPROP_YSIZE, 20)
            && ObjectSetInteger(this.chartId, name, OBJPROP_COLOR, clrWhiteSmoke)
            && ObjectSetInteger(this.chartId, name, OBJPROP_BGCOLOR, C'38,52,68')
            && ObjectSetInteger(this.chartId, name, OBJPROP_HIDDEN, true)
            && ObjectSetInteger(this.chartId, name, OBJPROP_SELECTABLE, false)
            && ObjectSetInteger(this.chartId, name, OBJPROP_TIMEFRAMES, periods);
    }

    /**
     * 描画失敗を一度記録し、次の更新で再生成する。
     */
    bool reportFailure() {
        if (!this.drawFailed) {
            this.logger.error(__FUNCTION__, "STATUS_PANEL_DRAW_FAILED error=" + IntegerToString(GetLastError()));
        }
        this.drawFailed = true;
        this.clear();

        return false;
    }
};

#endif
