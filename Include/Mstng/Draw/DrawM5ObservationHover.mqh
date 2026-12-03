//+------------------------------------------------------------------+
//|                                      DrawM5ObservationHover.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_M5_OBSERVATION_HOVER_MQH
#define MSTNG_DRAW_M5_OBSERVATION_HOVER_MQH

#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Draw\DrawChartObjectRegistry.mqh>
#include <Mstng\Draw\DrawElliotTable.mqh>
#include <Mstng\Draw\ElliotPanelSavedAdapter.mqh>

/**
 * 保存M5観測のホバー配置・差分描画・非表示を管理する。
 * 対象マーカーの検出と保存パネルの操作は呼出側で行う。
 */
class DrawM5ObservationHover {
public:
    /**
     * 描画先と所有オブジェクトの接頭辞を保持する。
     */
    DrawM5ObservationHover(const long fromChartId, const string fromPrefix) : hoverObjects(true) {
        this.chartId = fromChartId;
        this.prefix = fromPrefix;
        this.hoverLeft = 0;
        this.hoverTop = 0;
        this.hoverWidth = 0;
        this.hoverHeight = 0;
        this.drawingSucceeded = true;
    }

    /**
     * 所有するホバー描画だけを解放する。
     */
    ~DrawM5ObservationHover() {
        this.clear();
    }

    /**
     * 描画要素と表示領域を解除する。
     */
    void clear() {
        this.hoverObjects.clear();
        this.hoverLeft = 0;
        this.hoverTop = 0;
        this.hoverWidth = 0;
        this.hoverHeight = 0;
    }

    /**
     * 表示中の領域に座標が含まれる場合true。
     */
    bool containsPoint(const int fromX, const int fromY) {
        return fromX >= this.hoverLeft && fromX < this.hoverLeft + this.hoverWidth
            && fromY >= this.hoverTop && fromY < this.hoverTop + this.hoverHeight;
    }

    /**
     * 直前の描画設定が成功した場合true。表示領域不足は描画エラーに含めない。
     */
    bool isDrawingSucceeded() { return this.drawingSucceeded; }

    /**
     * 目印を覆わない位置へ配置し、内容・位置の差分と不要項目だけを更新する。
     * @return ホバーを表示できた場合true。
     */
    bool draw(const M5ObservationHistoryRecord &fromRecord, const int fromX, const int fromY,
            const int fromChartWidth, const int fromChartHeight) {
        this.drawingSucceeded = true;
        int panelWidth = MathMin(460, fromChartWidth - 16);
        int panelHeight = 310;
        if (fromChartHeight < panelHeight + 16) {
            panelHeight = 220;
        }
        if (fromRecord.id <= 0 || fromChartHeight < panelHeight + 16) {
            panelHeight = 100;
        }
        if (panelWidth < 180 || fromChartHeight < panelHeight + 16) {
            this.clear();

            return false;
        }

        int left = fromX + 16;
        int top = MathMax(8, MathMin(fromChartHeight - panelHeight - 8, fromY - 12));
        if (left + panelWidth > fromChartWidth - 8) {
            if (fromX - panelWidth - 16 >= 8) {
                left = fromX - panelWidth - 16;
            } else if (fromY + panelHeight + 16 <= fromChartHeight - 8) {
                left = MathMax(8, MathMin(fromChartWidth - panelWidth - 8, fromX - panelWidth / 2));
                top = fromY + 16;
            } else if (fromY - panelHeight - 16 >= 8) {
                left = MathMax(8, MathMin(fromChartWidth - panelWidth - 8, fromX - panelWidth / 2));
                top = fromY - panelHeight - 16;
            } else {
                int rightSpace = fromChartWidth - fromX - 24;
                int leftSpace = fromX - 24;
                panelWidth = MathMax(rightSpace, leftSpace);
                if (panelWidth < 180) {
                    this.clear();

                    return false;
                }

                if (leftSpace > rightSpace) {
                    left = 8;
                }
            }
        }

        int textLimit = MathMax(8, (panelWidth - 20) / 12);
        if (!this.hoverObjects.isEmpty() && ObjectFind(this.chartId, this.prefix + "HoverBackground") < 0) {
            // 背景だけが削除された場合は、文字を覆わない作成順で復元する。
            this.clear();
        }

        this.hoverObjects.begin(this.chartId);
        this.drawBackground(left, top, panelWidth, panelHeight, "HoverBackground", 30);
        string title = "M5保存波動 / " + ElliotPanelSavedAdapter::sourceText(fromRecord);
        if (ChartPeriod(this.chartId) == PERIOD_H1) {
            title = "MN1～H1波動［M5保存］ / " + ElliotPanelSavedAdapter::sourceText(fromRecord);
        }
        this.drawLabel("HoverTitle", shorten(title, textLimit), left + 10, top + 8,
            9, clrWhiteSmoke, title, 31);
        string stamp = "SRV " + ElliotPanelSavedAdapter::timeText(fromRecord.barTime);
        if (fromRecord.jstTime > 0) {
            stamp = "JST " + ElliotPanelSavedAdapter::timeText(fromRecord.jstTime);
        }

        this.drawLabel("HoverTime", shorten(stamp, textLimit), left + 10, top + 28,
            9, clrSilver, "\n", 31);
        if (panelHeight == 100) {
            string explanation = "7足表示にはチャートを広げてください";
            if (fromRecord.id <= 0) {
                explanation = "このM5時刻の記録はありません";
                if (ChartPeriod(this.chartId) == PERIOD_H1) {
                    explanation = "このH1時間内のM5保存観測はありません";
                }
            }

            this.drawLabel("HoverMessage", shorten(explanation, textLimit), left + 10, top + 50,
                9, clrSilver, "\n", 31);
        } else {
            string capture = "取得 SRV " + ElliotPanelSavedAdapter::timeText(fromRecord.captureTime);
            this.drawLabel("HoverCapture", shorten(capture, textLimit), left + 10, top + 46,
                8, clrSilver, "\n", 31);
            int firstFrame = 0;
            int frameEnd = 7;
            if (ChartPeriod(this.chartId) == PERIOD_H1) {
                frameEnd = 5;
            }

            for (int i = firstFrame; i < frameEnd; i++) {
                string text = ElliotPanelSavedAdapter::frameName(i) + "  "
                    + waveText(fromRecord.frames[i], textLimit - 6);
                this.drawLabel("HoverFrame" + IntegerToString(i), text,
                    left + 10, top + 66 + (i - firstFrame) * 18, 9, waveColor(fromRecord.frames[i]), "\n", 31);
            }

            if (panelHeight >= 310) {
                this.drawStrengthTable(fromRecord.strength, "HoverStrength", left + 10, top + 198,
                    panelWidth - 20, 9, 31, true);
            }
        }

        string hint = "クリックで詳細を固定表示";
        if (panelHeight == 220) {
            hint = "クリック詳細で通貨強弱を確認";
        }

        this.drawLabel("HoverHint", shorten(hint, textLimit),
            left + 10, top + panelHeight - 21, 8, clrSilver, "\n", 31);

        bool hoverFinished = this.hoverObjects.finish();
        bool hoverSucceeded = this.drawingSucceeded && hoverFinished;
        this.drawingSucceeded = hoverSucceeded;
        if (!hoverSucceeded) {
            this.clear();
        } else {
            this.hoverLeft = left;
            this.hoverTop = top;
            this.hoverWidth = panelWidth;
            this.hoverHeight = panelHeight;
        }

        return hoverSucceeded;
    }

private:
    /** 描画先チャート。 */
    long chartId;

    /** 所有オブジェクトの接頭辞。 */
    string prefix;

    /** ホバーの名前と送信済み設定。 */
    DrawChartObjectRegistry hoverObjects;

    /** 表示領域の左端。 */
    int hoverLeft;

    /** 表示領域の上端。 */
    int hoverTop;

    /** 表示領域の幅。 */
    int hoverWidth;

    /** 表示領域の高さ。 */
    int hoverHeight;

    /** 今回の描画設定が成功している場合true。 */
    bool drawingSucceeded;

    /**
     * 観測と同じM5時刻の通貨強弱を、両順位・順位差・前M5比の2行で表示する。
     */
    void drawStrengthTable(const M5ObservationHistoryStrength &fromStrength, const string fromKey,
            const int fromX, const int fromY, const int fromWidth, const int fromSize,
            const long fromZOrder, const bool fromHover) {
        string tooltip = "同じM5時刻の通貨強弱DB履歴です。観測保存時点の値とは限りません。";
        if (fromStrength.runId > 0) {
            tooltip += "\n通貨強弱 Run " + IntegerToString(fromStrength.runId);
        }
        if (fromHover) {
            tooltip = "\n";
        }

        string title = ElliotPanelSavedAdapter::strengthTitle(fromStrength);
        this.drawLabel(fromKey + "Title", fitText(title, fromWidth, fromSize),
            fromX, fromY, fromSize, clrWhiteSmoke, tooltip, fromZOrder);
        string status = ElliotPanelSavedAdapter::strengthStatusText(fromStrength);
        if (status != "") {
            this.drawLabel(fromKey + "Status", fitText(status, fromWidth, fromSize),
                fromX, fromY + 28, fromSize, clrSilver, tooltip, fromZOrder);

            return;
        }
        if (fromWidth < 340) {
            this.drawLabel(fromKey + "Small", fitText("通貨強弱はクリック詳細で確認", fromWidth, fromSize),
                fromX, fromY + 28, fromSize, clrSilver, tooltip, fromZOrder);

            return;
        }

        int columnWidths[5];
        columnWidths[0] = fromWidth * 22 / 100;
        columnWidths[1] = fromWidth * 18 / 100;
        columnWidths[2] = fromWidth * 18 / 100;
        columnWidths[3] = fromWidth * 18 / 100;
        columnWidths[4] = fromWidth - columnWidths[0] - columnWidths[1] - columnWidths[2] - columnWidths[3];
        string headers[5];
        headers[0] = "期間";
        headers[1] = fromStrength.baseCurrency;
        headers[2] = fromStrength.quoteCurrency;
        headers[3] = "順位差";
        headers[4] = "前M5比";
        int positionX = fromX;
        for (int i = 0; i < 5; i++) {
            this.drawLabel(fromKey + "Header" + IntegerToString(i), fitText(headers[i], columnWidths[i] - 6, 9),
                positionX, fromY + 20, 9, clrSilver, tooltip, fromZOrder);
            positionX += columnWidths[i];
        }

        this.drawStrengthRow(fromStrength.longMedium, "長中期", fromKey + "LongMedium",
            fromX, fromY + 38, columnWidths, fromSize, fromZOrder, fromHover);
        this.drawStrengthRow(fromStrength.mediumShort, "中短期", fromKey + "MediumShort",
            fromX, fromY + 58, columnWidths, fromSize, fromZOrder, fromHover);
    }

    /**
     * 順位差と前M5比を別々の色にし、優位方向と増減方向を区別する。
     */
    void drawStrengthRow(const M5ObservationHistoryStrengthPeriod &fromPeriod, const string fromTitle,
            const string fromKey, const int fromX, const int fromY, const int &fromWidths[],
            const int fromSize, const long fromZOrder, const bool fromHover) {
        string values[5];
        values[0] = fromTitle;
        values[1] = strengthRankText(fromPeriod.baseRank, fromPeriod.valid);
        values[2] = strengthRankText(fromPeriod.quoteRank, fromPeriod.valid);
        values[3] = strengthGapText(fromPeriod);
        values[4] = strengthDeltaText(fromPeriod);
        color colors[5];
        colors[0] = clrWhiteSmoke;
        colors[1] = strengthValueColor(0, fromPeriod.valid);
        colors[2] = strengthValueColor(0, fromPeriod.valid);
        colors[3] = strengthValueColor(fromPeriod.gap, fromPeriod.valid);
        colors[4] = strengthValueColor(fromPeriod.delta, fromPeriod.valid && fromPeriod.comparable);
        int positionX = fromX;
        for (int i = 0; i < 5; i++) {
            string tooltip = values[i];
            if (fromHover) {
                tooltip = "\n";
            }

            this.drawLabel(fromKey + "Cell" + IntegerToString(i), fitText(values[i], fromWidths[i] - 6, fromSize),
                positionX, fromY, fromSize, colors[i], tooltip, fromZOrder);
            positionX += fromWidths[i];
        }
    }

    /**
     * 保存された有効な通貨順位だけを表示する。
     */
    static string strengthRankText(const int fromRank, const bool fromValid) {
        if (!fromValid) {
            return "未記録";
        }

        return IntegerToString(fromRank) + "位";
    }

    /**
     * 基軸通貨に対する強弱を符号付きの順位差で表示する。
     */
    static string strengthGapText(const M5ObservationHistoryStrengthPeriod &fromPeriod) {
        if (!fromPeriod.valid) {
            return "未記録";
        }
        if (fromPeriod.gap == 0) {
            return "0";
        }

        return StringFormat("%+d", fromPeriod.gap);
    }

    /**
     * 直前M5との比較可否を明示し、順位差の増減を矢印で示す。
     */
    static string strengthDeltaText(const M5ObservationHistoryStrengthPeriod &fromPeriod) {
        if (!fromPeriod.valid) {
            return "未記録";
        }
        if (!fromPeriod.comparable) {
            return "比較なし";
        }
        if (fromPeriod.delta > 0) {
            return StringFormat("↑ +%d", fromPeriod.delta);
        }
        if (fromPeriod.delta < 0) {
            return StringFormat("↓ %d", fromPeriod.delta);
        }

        return "→ 0";
    }

    /**
     * 順位差・増減の正負を水色・ピンクにし、ゼロと欠損を区別する。
     */
    static color strengthValueColor(const int fromValue, const bool fromValid) {
        if (!fromValid) {
            return clrSilver;
        }
        if (fromValue > 0) {
            return clrAqua;
        }
        if (fromValue < 0) {
            return clrHotPink;
        }

        return clrWhite;
    }

    /**
     * 実際のフォント幅を確認し、隣の列へはみ出さない長さへ省略する。
     */
    static string fitText(const string fromText, const int fromWidth, const int fromSize) {
        return DrawElliotTable::fitText(fromText, fromWidth, "MS Gothic", fromSize);
    }

    /**
     * 背景だけを描き、チャートオブジェクトの縮尺計算へ価格座標を追加しない。
     */
    void drawBackground(const int fromX, const int fromY, const int fromWidth, const int fromHeight,
            const string fromKey = "PanelBackground", const long fromZOrder = 20,
            const color fromBackground = C'24,29,38') {
        string name = this.prefix + fromKey;
        if (!this.hoverObjects.ensure(name, OBJ_RECTANGLE_LABEL)) {
            this.drawingSucceeded = false;

            return;
        }

        bool success = this.hoverObjects.setInteger(name, OBJPROP_CORNER, CORNER_LEFT_UPPER)
            && this.hoverObjects.setInteger(name, OBJPROP_XDISTANCE, fromX)
            && this.hoverObjects.setInteger(name, OBJPROP_YDISTANCE, fromY)
            && this.hoverObjects.setInteger(name, OBJPROP_XSIZE, fromWidth)
            && this.hoverObjects.setInteger(name, OBJPROP_YSIZE, fromHeight)
            && this.hoverObjects.setInteger(name, OBJPROP_BGCOLOR, fromBackground)
            && this.hoverObjects.setInteger(name, OBJPROP_BORDER_TYPE, BORDER_FLAT)
            && this.hoverObjects.setInteger(name, OBJPROP_COLOR, clrSlateGray)
            && this.hoverObjects.setInteger(name, OBJPROP_BACK, false)
            && this.hoverObjects.setInteger(name, OBJPROP_SELECTABLE, false)
            && this.hoverObjects.setInteger(name, OBJPROP_SELECTED, false)
            && this.hoverObjects.setInteger(name, OBJPROP_HIDDEN, true)
            && this.hoverObjects.setInteger(name, OBJPROP_ZORDER, fromZOrder)
            && this.hoverObjects.setString(name, OBJPROP_TOOLTIP, "\n");
        this.drawingSucceeded = this.drawingSucceeded && success;
    }

    /**
     * 指定レジストリで変更した設定だけを送信する。失敗した設定は次回再試行する。
     */
    bool drawCachedLabel(DrawChartObjectRegistry &fromObjects, const string fromName,
            const string fromText, const int fromX, const int fromY,
            const int fromSize, const color fromColor, const string fromTooltip, const long fromZOrder,
            const ENUM_ANCHOR_POINT fromAnchor) {
        if (!fromObjects.ensure(fromName, OBJ_LABEL)) {
            return false;
        }

        return fromObjects.setInteger(fromName, OBJPROP_CORNER, CORNER_LEFT_UPPER)
            && fromObjects.setInteger(fromName, OBJPROP_ANCHOR, fromAnchor)
            && fromObjects.setInteger(fromName, OBJPROP_XDISTANCE, fromX)
            && fromObjects.setInteger(fromName, OBJPROP_YDISTANCE, fromY)
            && fromObjects.setInteger(fromName, OBJPROP_COLOR, fromColor)
            && fromObjects.setInteger(fromName, OBJPROP_FONTSIZE, fromSize)
            && fromObjects.setInteger(fromName, OBJPROP_BACK, false)
            && fromObjects.setInteger(fromName, OBJPROP_SELECTABLE, false)
            && fromObjects.setInteger(fromName, OBJPROP_SELECTED, false)
            && fromObjects.setInteger(fromName, OBJPROP_HIDDEN, true)
            && fromObjects.setInteger(fromName, OBJPROP_ZORDER, fromZOrder)
            && fromObjects.setString(fromName, OBJPROP_FONT, "MS Gothic")
            && fromObjects.setString(fromName, OBJPROP_TEXT, fromText)
            && fromObjects.setString(fromName, OBJPROP_TOOLTIP, fromTooltip);
    }

    /**
     * 保存済みWave方向を色へ変換し、未記録・方向不明は灰色にする。
     */
    static color waveColor(const M5ObservationHistoryFrame &fromFrame) {
        ElliotTableRowData row;
        ElliotPanelSavedAdapter::fillTableRow(fromFrame, "", row);
        ElliotTablePalette palette;

        return ElliotTableFormatter::waveColor(row, palette);
    }

    /**
     * 主波・副次波を省略上限に収め、保存済みWave方向を前へ付ける。
     */
    static string waveText(const M5ObservationHistoryFrame &fromFrame, const int fromLimit) {
        ElliotTableRowData row;
        ElliotPanelSavedAdapter::fillTableRow(fromFrame, "", row);

        return ElliotTableFormatter::waveText(row, fromLimit);
    }

    /**
     * 上限を超えた文字列を省略記号付きで短縮する。上限0は全文を保持する。
     */
    static string shorten(const string fromText, const int fromLimit) {
        if (fromLimit <= 0 || StringLen(fromText) <= fromLimit) {
            return fromText;
        }

        return StringSubstr(fromText, 0, fromLimit - 1) + "…";
    }

    /**
     * 固定画面座標の文字を表示する。
     */
    bool drawLabel(const string fromKey, const string fromText, const int fromX, const int fromY,
            const int fromSize, const color fromColor, const string fromTooltip, const long fromZOrder,
            const ENUM_ANCHOR_POINT fromAnchor = ANCHOR_LEFT_UPPER) {
        string name = this.prefix + fromKey;
        bool success = this.drawCachedLabel(this.hoverObjects, name, fromText, fromX, fromY,
            fromSize, fromColor, fromTooltip, fromZOrder, fromAnchor);
        this.drawingSucceeded = this.drawingSucceeded && success;

        return success;
    }
};

#endif // MSTNG_DRAW_M5_OBSERVATION_HOVER_MQH
