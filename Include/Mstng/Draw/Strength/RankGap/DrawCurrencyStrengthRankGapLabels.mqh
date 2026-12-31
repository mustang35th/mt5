//+------------------------------------------------------------------+
//|                            DrawCurrencyStrengthRankGapLabels.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property strict

#ifndef MSTNG_DRAW_CURRENCY_STRENGTH_RANK_GAP_LABELS_MQH
#define MSTNG_DRAW_CURRENCY_STRENGTH_RANK_GAP_LABELS_MQH

#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Constant\ConstantCurrency.mqh>
#include <Mstng\Draw\Cache\DrawTextSizeCache.mqh>
#include <Mstng\Draw\Chart\ChartRedrawRequest.mqh>
#include <Mstng\Draw\Strength\RankDelta\DrawCurrencyStrengthRankDeltaPanel.mqh>
#include <Mstng\Draw\Strength\RankGap\DrawCurrencyStrengthRankGapCoordinates.mqh>
#include <Mstng\Draw\Strength\RankGap\DrawCurrencyStrengthRankGapLayout.mqh>
#include <Mstng\Draw\Strength\RankGap\DrawCurrencyStrengthRankGapSnapshot.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * 変化点で0ラインと順位差線に挟まれた領域の上に基軸順位、下に決済順位を表示する。
 * 順位文字の横に現在の順位差と前足比を表示し、前足比の増減で色分けする。
 * 保持済みバッファだけを参照し、同一画面・同一データの再配置を省く。
 */
class DrawCurrencyStrengthRankGapLabels : public DrawCurrencyStrengthRankGapLayout {
public:
    /**
     * インスタンス固有の描画名と、表示色・再描画要求先・目盛り単位の間隔を保持する。
     */
    DrawCurrencyStrengthRankGapLabels(const long fromChartId, const string fromObjectSuffix,
            const string fromBaseCurrency, const string fromQuoteCurrency,
            ChartRedrawRequest *fromRedrawRequest, const double fromLineGapUnits = 0.5,
            DrawCurrencyStrengthRankDeltaPanel *fromPanel = NULL, const string fromShortName = "") {
        this.chartId = fromChartId;
        this.prefix = Constant::PREFIX_FIXED + "GapRanks_" + StringSubstr(fromObjectSuffix, 0, 30) + "_";
        this.baseCurrency = fromBaseCurrency;
        this.quoteCurrency = fromQuoteCurrency;
        this.colors[0] = ConstantCurrency::getColor(fromBaseCurrency);
        this.colors[1] = ConstantCurrency::getColor(fromQuoteCurrency);
        this.colors[2] = clrAqua;
        this.colors[3] = clrHotPink;
        this.lineGapUnits = MathMax(0.0, fromLineGapUnits);
        this.redrawRequest = fromRedrawRequest;
        this.panel = fromPanel;
        this.shortName = fromShortName;
        this.lastViewKey = "";
        this.resetObjectChecks(false);
        for (int i = 0; i < ArraySize(this.obstacles); i++) {
            this.obstacles[i].SetBound(0, 0, 0, 0);
        }
    }

    /**
     * 所有する順位ラベルだけを解放する。
     */
    ~DrawCurrencyStrengthRankGapLabels() {
        this.clear();
    }

    /**
     * 少数ずつ行う存在確認が必要か返す。チャートAPIは期限に達した場合だけ呼び出す。
     */
    bool needsObjectCheck() {
        ulong now = GetTickCount64();

        return ArraySize(this.items) > 0 && (!this.hasObjectCheckTime || now < this.lastObjectCheckTicks
            || now - this.lastObjectCheckTicks >= 1000);
    }

    /**
     * 定期巡回からラベルの欠損を確認する。falseの場合は通常の描画処理で復旧する。
     */
    bool checkObjects(const int fromSubWindow) {
        return this.objectsReady(fromSubWindow);
    }

    /**
     * 順位文字の余白を含む固定の表示範囲±11を返す。
     *
     * @param fromHeight サブ画面の高さ。
     * @param toMinimum 縦軸の最小値−11。
     * @param toMaximum 縦軸の最大値＋11。
     * @return 有効な画面の高さの場合true。
     */
    bool getDisplayRange(const int fromHeight, double &toMinimum, double &toMaximum) {
        if (fromHeight <= 0) {
            return false;
        }

        toMinimum = -11.0;
        toMaximum = 11.0;

        return true;
    }

    /**
     * 変更時だけ可視変化点を再配置する。欠けた自分のラベルも復旧する。
     *
     * @param fromGap 最新足が添字0の順位差。欠損はEMPTY_VALUE。
     * @param fromBaseRank 同じ添字の基軸通貨順位。
     * @param fromQuoteRank 同じ添字の決済通貨順位。
     * @param fromBarTime 同じ添字のチャート足時刻。
     * @param fromDataChanged 前回描画後にバッファが変更された場合true。
     * @param fromCoordinates 今回の描画処理で共有する座標。NULLの場合はこの描画だけで取得する。
     * @return 全ラベルを反映済み、または変更不要の場合true。
     */
    bool draw(const int fromSubWindow, const double &fromGap[], const double &fromBaseRank[],
            const double &fromQuoteRank[], const double &fromBarTime[], const bool fromDataChanged,
            DrawCurrencyStrengthRankGapCoordinates *fromCoordinates = NULL) {
        if (fromSubWindow < 1) {
            return false;
        }

        int width = (int)ChartGetInteger(this.chartId, CHART_WIDTH_IN_PIXELS);
        int height = (int)ChartGetInteger(this.chartId, CHART_HEIGHT_IN_PIXELS, fromSubWindow);
        int offset = (int)ChartGetInteger(this.chartId, CHART_WINDOW_YDISTANCE, fromSubWindow);
        int firstVisible = (int)ChartGetInteger(this.chartId, CHART_FIRST_VISIBLE_BAR);
        int visibleBars = (int)ChartGetInteger(this.chartId, CHART_VISIBLE_BARS);
        int scale = (int)ChartGetInteger(this.chartId, CHART_SCALE);
        double minimum = ChartGetDouble(this.chartId, CHART_PRICE_MIN, fromSubWindow);
        double maximum = ChartGetDouble(this.chartId, CHART_PRICE_MAX, fromSubWindow);
        double shiftSize = ChartGetDouble(this.chartId, CHART_SHIFT_SIZE);
        bool shifted = (bool)ChartGetInteger(this.chartId, CHART_SHIFT);
        if (width <= 0 || height <= 0 || offset < 0 || firstVisible < 0 || visibleBars <= 0
                || !MathIsValidNumber(minimum) || !MathIsValidNumber(maximum) || maximum <= minimum) {
            return false;
        }

        int count = MathMin(MathMin(ArraySize(fromGap), ArraySize(fromBarTime)),
            MathMin(ArraySize(fromBaseRank), ArraySize(fromQuoteRank)));
        string viewKey = StringFormat("%d:%d:%d:%d:%d:%d:%d:%d:%.12f:%.12f:%.8f:%d",
            fromSubWindow, width, height, offset, firstVisible, visibleBars, scale, count,
            minimum, maximum, shiftSize, (int)shifted);
        string coordinateViewKey = viewKey;
        if (!this.textSizeCache.prepare("MS Gothic", -90) || !this.prepareObstacles(fromSubWindow, width, viewKey)) {
            this.lastViewKey = "";

            return false;
        }

        viewKey += ":" + this.textSizeCache.getContextKey();
        int newest = MathMax(0, firstVisible - visibleBars - 1);
        int oldest = MathMin(count - 2, firstVisible + 1);
        int pointOldest = MathMin(count - 1, oldest + 1);
        if (this.lastViewKey == viewKey && this.objectsReady(fromSubWindow)
                && (!fromDataChanged || (this.snapshot.matches(fromGap, fromBarTime, newest, pointOldest)
                    && this.snapshot.matchesRanks(fromBaseRank, fromQuoteRank, newest)))) {
            return true;
        }

        this.candidateStorageReady = true;
        DrawCurrencyStrengthRankGapCoordinates localCoordinates;
        DrawCurrencyStrengthRankGapCoordinates *coordinates = fromCoordinates;
        if (coordinates == NULL) {
            coordinates = GetPointer(localCoordinates);
        }

        if (!coordinates.prepare(this.chartId, fromSubWindow, coordinateViewKey, fromGap, fromBarTime,
                newest, MathMin(count - 1, oldest + 1), offset)
                || !this.prepareSegmentIndex(coordinates.points)) {
            this.lastViewKey = "";

            return false;
        }

        int labelIndexes[];
        int visibleCount = MathMax(0, oldest - newest + 1);
        if (ArrayResize(labelIndexes, visibleCount) != visibleCount) {
            this.lastViewKey = "";

            return false;
        }

        int used = 0;
        bool succeeded = true;
        int zeroY = 0;
        bool zeroReady = false;
        for (int i = newest; i <= oldest; i++) {
            if (!this.isChangedPoint(fromGap, fromBaseRank, fromQuoteRank, fromBarTime, i)) {
                continue;
            }

            int pointIndex = i - newest;
            if (!coordinates.points[pointIndex].valid) {
                continue;
            }

            int pointX = coordinates.points[pointIndex].left;
            int pointY = coordinates.points[pointIndex].top;
            // 画面外の変化点自体は表示対象にしない。
            if (pointX < 0 || pointX >= width || pointY < 0 || pointY > height) {
                continue;
            }

            if (!zeroReady) {
                if (!coordinates.getZeroY(coordinates.points[pointIndex].time, zeroY)) {
                    this.lastViewKey = "";

                    return false;
                }

                zeroReady = true;
            }

            datetime rankTime = (datetime)((long)fromBarTime[i] / 300 * 300);
            string tooltip = StringFormat("%s（基軸）%d→%d位 / %s（決済）%d→%d位｜順位差 %+d｜前足比 %+d\n%s SRV",
                this.baseCurrency, (int)fromBaseRank[i + 1], (int)fromBaseRank[i],
                this.quoteCurrency, (int)fromQuoteRank[i + 1], (int)fromQuoteRank[i],
                (int)fromGap[i], (int)fromGap[i] - (int)fromGap[i + 1],
                TimeUtil::formatYyyymmddhhmiss(rankTime));
            string texts[2];
            texts[0] = this.formatRank((int)fromBaseRank[i], (int)fromBaseRank[i + 1]);
            texts[1] = this.formatRank((int)fromQuoteRank[i], (int)fromQuoteRank[i + 1]);
            int labelLefts[2];
            int labelTops[2];
            int labelWidths[2];
            int labelHeights[2];
            bool pairReady = true;
            for (int j = 0; j < 2; j++) {
                uint labelWidth = 0;
                uint labelHeight = 0;
                if (!this.textSizeCache.getSize(texts[j], labelWidth, labelHeight)) {
                    succeeded = false;
                    pairReady = false;
                    break;
                }

                if (width < (int)labelWidth + 8) {
                    pairReady = false;
                    break;
                }

                int left = MathMax(4, MathMin(width - (int)labelWidth - 4, pointX - (int)labelWidth / 2));
                int lineTop = pointY;
                int lineBottom = pointY;
                // 線幅2の縁も含め、実際の文字位置の左右2pxまで確認する。
                this.findLineBounds(coordinates.points, left - 2, left + (int)labelWidth + 2,
                    pointY, lineTop, lineBottom);
                if (!this.findRankTop(left, lineTop, lineBottom, zeroY, (int)labelWidth,
                        (int)labelHeight, height, maximum - minimum, used, j == 0, labelTops[j])) {
                    pairReady = false;
                    break;
                }

                labelLefts[j] = left;
                labelWidths[j] = (int)labelWidth;
                labelHeights[j] = (int)labelHeight;
            }

            // 片方だけを残さず、上下の配置を確保できた変化点を一組で反映する。
            if (!pairReady) {
                continue;
            }

            if (!this.ensureItem(used) || !this.ensureItem(used + 1)) {
                succeeded = false;
                break;
            }

            labelIndexes[used / 2] = i;
            for (int j = 0; j < 2; j++) {
                this.items[used].left = labelLefts[j];
                this.items[used].top = labelTops[j];
                this.items[used].width = labelWidths[j];
                this.items[used].height = labelHeights[j];
                succeeded = this.updateItem(used, fromSubWindow, j, labelLefts[j],
                    labelTops[j], texts[j], tooltip) && succeeded;
                used++;
            }
        }

        // 全通貨順位の位置を先に確保し、追加文字によって順位の組を減らさない。
        int pairCount = used / 2;
        for (int i = 0; i < pairCount; i++) {
            int baseIndex = i * 2;
            if (!this.items[baseIndex].valuesReady || !this.items[baseIndex + 1].valuesReady) {
                continue;
            }

            int dataIndex = labelIndexes[i];
            int gap = (int)fromGap[dataIndex];
            int delta = gap - (int)fromGap[dataIndex + 1];
            string text = StringFormat("差 %+d（Δ%+d）", gap, delta);
            int gapPart = 2;
            if (delta < 0) {
                gapPart = 3;
            }

            uint labelWidth = 0;
            uint labelHeight = 0;
            if (!this.textSizeCache.getSize(text, labelWidth, labelHeight)) {
                succeeded = false;
                continue;
            }

            int left = 0;
            int top = 0;
            if (!this.findGapPosition(coordinates.points, coordinates.points[dataIndex - newest].top,
                    baseIndex, (int)labelWidth, (int)labelHeight, width, height,
                    maximum - minimum, used, left, top)) {
                continue;
            }

            if (!this.ensureItem(used)) {
                succeeded = false;
                break;
            }

            this.items[used].left = left;
            this.items[used].top = top;
            this.items[used].width = (int)labelWidth;
            this.items[used].height = (int)labelHeight;
            succeeded = this.updateItem(used, fromSubWindow, gapPart, left, top,
                text, this.items[baseIndex].tooltip) && succeeded;
            used++;
        }

        succeeded = this.trimItems(used) && succeeded && this.candidateStorageReady;
        this.lastViewKey = "";
        if (succeeded) {
            succeeded = this.snapshot.capture(fromGap, fromBarTime, newest, pointOldest)
                && this.snapshot.captureRanks(fromBaseRank, fromQuoteRank, newest);
        }

        if (succeeded) {
            this.lastViewKey = viewKey;
            this.resetObjectChecks(true);
        }

        return succeeded;
    }

    /**
     * このインスタンスが所有するラベルだけを削除する。
     */
    void clear() {
        this.resetObjectChecks(false);
        this.snapshot.clear();
        this.textSizeCache.clear();
        this.clearSegments();
        ResetLastError();
        int removedCount = ObjectsDeleteAll(this.chartId, this.prefix, -1, OBJ_LABEL);
        if (GetLastError() == 0) {
            ArrayFree(this.items);
        }

        this.lastViewKey = "";
        if (removedCount > 0) {
            this.requestRedraw();
        }
    }

private:
    /** 次に存在確認するラベル位置。 */
    int nextObjectCheckIndex;

    /** 最後に存在確認した経過ミリ秒。 */
    ulong lastObjectCheckTicks;

    /** 存在確認の基準時刻を持つ場合true。 */
    bool hasObjectCheckTime;

    /** 検出した欠損がまだ正常描画で復旧されていない場合true。 */
    bool objectCheckFailed;

    /** 最後に正常配置した範囲と隣接足の順位・時刻。 */
    DrawCurrencyStrengthRankGapSnapshot snapshot;

    /** 順位・差分・見出しの実測文字サイズ。 */
    DrawTextSizeCache textSizeCache;

    /** 描画対象のチャート。 */
    long chartId;

    /** このインスタンス専用のオブジェクト名接頭辞。 */
    string prefix;

    /** 左側の順位に対応する通貨名。 */
    string baseCurrency;

    /** 右側の順位に対応する通貨名。 */
    string quoteCurrency;

    /** 基軸・決済・買い方向の差分・売り方向の差分の固定色。 */
    color colors[4];

    /** 右上の状態欄と再読込ボタンを描画するパネル。 */
    DrawCurrencyStrengthRankDeltaPanel *panel;

    /** MT5が左上の見出しに表示する短縮名。 */
    string shortName;

    /** 最後に正常配置した画面構成。 */
    string lastViewKey;

    /** イベント末尾でまとめる再描画要求先。 */
    ChartRedrawRequest *redrawRequest;

    /**
     * パネルと標準見出しの領域を求め、領域が変化した場合だけ再配置できるようにする。
     */
    bool prepareObstacles(const int fromSubWindow, const int fromWidth, string &toViewKey) {
        if (this.panel != NULL && !this.panel.getOccupiedBounds(fromSubWindow, fromWidth, this.obstacles)) {
            return false;
        }

        // MT5の標準見出しはオブジェクトではないため、短縮名と末尾の順位差・両順位の幅を見積もる。
        if (this.shortName != "") {
            uint textWidth = 0;
            uint textHeight = 0;
            if (!this.textSizeCache.getSize(this.shortName + "  -7  8  8", textWidth, textHeight)) {
                return false;
            }

            this.obstacles[4].SetBound(0, 0, 6 + (int)textWidth, 2 + (int)textHeight);
        }

        for (int i = 0; i < ArraySize(this.obstacles); i++) {
            toViewKey += StringFormat(":%d,%d,%d,%d", this.obstacles[i].left, this.obstacles[i].top,
                this.obstacles[i].right, this.obstacles[i].bottom);
        }

        return true;
    }

    /**
     * 比較可能な隣接足で順位差が変わったか確認する。同じM5枠は重複表示しない。
     */
    bool isChangedPoint(const double &fromGap[], const double &fromBaseRank[],
            const double &fromQuoteRank[], const double &fromBarTime[], const int fromIndex) {
        return fromGap[fromIndex] != EMPTY_VALUE && fromGap[fromIndex + 1] != EMPTY_VALUE
            && MathIsValidNumber(fromGap[fromIndex]) && MathIsValidNumber(fromGap[fromIndex + 1])
            && fromGap[fromIndex] != fromGap[fromIndex + 1]
            && fromBaseRank[fromIndex] >= 1 && fromBaseRank[fromIndex] <= 8
            && fromQuoteRank[fromIndex] >= 1 && fromQuoteRank[fromIndex] <= 8
            && fromBaseRank[fromIndex + 1] >= 1 && fromBaseRank[fromIndex + 1] <= 8
            && fromQuoteRank[fromIndex + 1] >= 1 && fromQuoteRank[fromIndex + 1] <= 8
            && fromBarTime[fromIndex + 1] > 0 && fromBarTime[fromIndex] > fromBarTime[fromIndex + 1]
            && (long)fromBarTime[fromIndex] / 300 != (long)fromBarTime[fromIndex + 1] / 300;
    }

    /**
     * 小さい順位への変化を上昇、大きい順位への変化を下降として付記する。
     */
    string formatRank(const int fromRank, const int fromPreviousRank) {
        string text = IntegerToString(fromRank);
        if (fromRank < fromPreviousRank) {
            return text + "↑";
        }

        if (fromRank > fromPreviousRank) {
            return text + "↓";
        }

        return text;
    }

    /**
     * 必要な表示枠だけを確保し、初期状態にする。
     */
    bool ensureItem(const int fromIndex) {
        if (fromIndex < ArraySize(this.items)) {
            return true;
        }

        if (ArrayResize(this.items, fromIndex + 1, 32) != fromIndex + 1) {
            return false;
        }

        ZeroMemory(this.items[fromIndex]);

        return true;
    }

    /**
     * 描画名をラベルの表示枠から生成する。
     */
    string getObjectName(const int fromIndex) {
        return this.prefix + IntegerToString(fromIndex);
    }

    /**
     * 1秒ごとに最大16個を巡回し、外部操作で消去されたラベルがあれば再配置する。
     * 不完全な確認結果は正常描画まで維持し、失敗した位置から再確認する。
     */
    bool objectsReady(const int fromSubWindow) {
        int count = ArraySize(this.items);
        if (count == 0) {
            this.resetObjectChecks(false);

            return true;
        }

        ulong now = GetTickCount64();
        if (this.hasObjectCheckTime && now >= this.lastObjectCheckTicks
                && now - this.lastObjectCheckTicks < 1000) {
            return !this.objectCheckFailed;
        }

        this.lastObjectCheckTicks = now;
        this.hasObjectCheckTime = true;
        if (this.nextObjectCheckIndex < 0 || this.nextObjectCheckIndex >= count) {
            this.nextObjectCheckIndex = 0;
        }

        int checkCount = MathMin(16, count);
        for (int i = 0; i < checkCount; i++) {
            int index = this.nextObjectCheckIndex;
            if (fromSubWindow < 1 || !this.items[index].created || !this.items[index].valuesReady
                    || ObjectFind(this.chartId, this.getObjectName(index)) != fromSubWindow) {
                this.objectCheckFailed = true;
                this.lastViewKey = "";

                return false;
            }

            this.nextObjectCheckIndex++;
            if (this.nextObjectCheckIndex >= count) {
                this.nextObjectCheckIndex = 0;
            }
        }

        return !this.objectCheckFailed;
    }

    /**
     * 初期化・終了時は巡回を解除し、正常再配置後はその時刻から次の巡回を始める。
     */
    void resetObjectChecks(const bool fromDrawSucceeded) {
        // 同じ画面の再配置で巡回中の位置と期限を巻き戻さない。
        if (fromDrawSucceeded && this.hasObjectCheckTime && !this.objectCheckFailed) {
            return;
        }

        this.nextObjectCheckIndex = 0;
        this.lastObjectCheckTicks = GetTickCount64();
        this.hasObjectCheckTime = fromDrawSucceeded;
        this.objectCheckFailed = false;
    }

    /**
     * フォント・表示色・操作可否など、固定項目を作成時だけ設定する。
     */
    bool configureItem(const string fromName, const int fromPart) {
        bool configured = ObjectSetInteger(this.chartId, fromName, OBJPROP_CORNER, CORNER_LEFT_UPPER);
        configured = ObjectSetInteger(this.chartId, fromName, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER) && configured;
        configured = ObjectSetInteger(this.chartId, fromName, OBJPROP_FONTSIZE, 9) && configured;
        configured = ObjectSetInteger(this.chartId, fromName, OBJPROP_COLOR, this.colors[fromPart]) && configured;
        configured = ObjectSetInteger(this.chartId, fromName, OBJPROP_BACK, false) && configured;
        configured = ObjectSetInteger(this.chartId, fromName, OBJPROP_SELECTABLE, false) && configured;
        configured = ObjectSetInteger(this.chartId, fromName, OBJPROP_SELECTED, false) && configured;
        configured = ObjectSetInteger(this.chartId, fromName, OBJPROP_HIDDEN, true) && configured;
        configured = ObjectSetInteger(this.chartId, fromName, OBJPROP_ZORDER, 1) && configured;
        configured = ObjectSetString(this.chartId, fromName, OBJPROP_FONT, "MS Gothic") && configured;

        return configured;
    }

    /**
     * 順位・差分ラベルを作成または再利用し、変更項目だけ反映する。
     */
    bool updateItem(const int fromIndex, const int fromSubWindow, const int fromPart,
            const int fromLeft, const int fromTop, const string fromText, const string fromTooltip) {
        string objectName = this.getObjectName(fromIndex);
        int objectWindow = fromSubWindow;
        if (this.objectCheckFailed || !this.items[fromIndex].created || !this.items[fromIndex].valuesReady
                || this.items[fromIndex].lastWindow != fromSubWindow) {
            objectWindow = ObjectFind(this.chartId, objectName);
        }

        if (objectWindow != fromSubWindow || !this.items[fromIndex].created) {
            this.items[fromIndex].valuesReady = false;
            this.items[fromIndex].created = false;
            if (objectWindow >= 0 && objectWindow != fromSubWindow) {
                if (!ObjectDelete(this.chartId, objectName)) {
                    return false;
                }

                objectWindow = -1;
            }

            if (objectWindow < 0
                    && !ObjectCreate(this.chartId, objectName, OBJ_LABEL, fromSubWindow, 0, 0)) {
                return false;
            }

            this.requestRedraw();
            if (!this.configureItem(objectName, fromPart)) {
                return false;
            }

            this.items[fromIndex].created = true;
        }

        bool succeeded = true;
        if (!this.items[fromIndex].valuesReady || this.items[fromIndex].lastPart != fromPart) {
            succeeded = ObjectSetInteger(this.chartId, objectName, OBJPROP_COLOR, this.colors[fromPart]) && succeeded;
            this.requestRedraw();
        }

        if (!this.items[fromIndex].valuesReady || this.items[fromIndex].lastLeft != fromLeft) {
            succeeded = ObjectSetInteger(this.chartId, objectName, OBJPROP_XDISTANCE, fromLeft) && succeeded;
            this.requestRedraw();
        }

        if (!this.items[fromIndex].valuesReady || this.items[fromIndex].lastTop != fromTop) {
            succeeded = ObjectSetInteger(this.chartId, objectName, OBJPROP_YDISTANCE, fromTop) && succeeded;
            this.requestRedraw();
        }

        if (!this.items[fromIndex].valuesReady || this.items[fromIndex].text != fromText) {
            succeeded = ObjectSetString(this.chartId, objectName, OBJPROP_TEXT, fromText) && succeeded;
            this.requestRedraw();
        }

        if (!this.items[fromIndex].valuesReady || this.items[fromIndex].tooltip != fromTooltip) {
            succeeded = ObjectSetString(this.chartId, objectName, OBJPROP_TOOLTIP, fromTooltip) && succeeded;
            this.requestRedraw();
        }

        this.items[fromIndex].valuesReady = succeeded;
        if (succeeded) {
            this.items[fromIndex].lastWindow = fromSubWindow;
            this.items[fromIndex].lastPart = fromPart;
            this.items[fromIndex].lastLeft = fromLeft;
            this.items[fromIndex].lastTop = fromTop;
            this.items[fromIndex].text = fromText;
            this.items[fromIndex].tooltip = fromTooltip;
        }

        return succeeded;
    }

    /**
     * 今回不要になったラベルを削除する。失敗した枠は再試行用に保持する。
     */
    bool trimItems(const int fromUsed) {
        bool succeeded = true;
        for (int i = fromUsed; i < ArraySize(this.items); i++) {
            string objectName = this.getObjectName(i);
            if (ObjectFind(this.chartId, objectName) >= 0) {
                if (!ObjectDelete(this.chartId, objectName)) {
                    succeeded = false;
                    continue;
                }

                this.requestRedraw();
            }

            this.items[i].created = false;
            this.items[i].valuesReady = false;
        }

        if (succeeded) {
            ArrayResize(this.items, fromUsed);
        }

        return succeeded;
    }

    /**
     * 表示変更の再描画を呼び出し元のイベント末尾へまとめる。
     */
    void requestRedraw() {
        if (this.redrawRequest != NULL) {
            this.redrawRequest.request();
        } else {
            ChartRedraw(this.chartId);
        }
    }
};

#endif // MSTNG_DRAW_CURRENCY_STRENGTH_RANK_GAP_LABELS_MQH
