//+------------------------------------------------------------------+
//|                                             DrawMonitorCells.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_MONITOR_CELLS_MQH
#define MSTNG_DRAW_MONITOR_CELLS_MQH

#include <Mstng\Common\AlertCorrectionTimeFrame.mqh>
#include <Mstng\Draw\Monitor\DrawMonitorObjectRegistry.mqh>
#include <Mstng\Draw\Monitor\MonitorEntryFormatter.mqh>
#include <Mstng\Draw\Monitor\MonitorStrengthFormatter.mqh>
#include <Mstng\Draw\Monitor\MonitorTimeFormatter.mqh>
#include <Mstng\Draw\Monitor\MonitorWaveFormatter.mqh>
#include <Mstng\Draw\Monitor\ZigZagElliotMonitorLayout.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\ZigZagElliotEntryText.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Scan\ZigZagElliotMonitorSymbolState.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorFrame.mqh>

/**
 * 通常・詳細表示のセルと分割ラベルを描画し、不要になった行と波動部品を削除する。
 */
class DrawMonitorCells {
public:
    /**
     * 現在の描画先と配置を参照する。描画オブジェクトは一覧側のレジストリで一括管理する。
     */
    void configure(DrawMonitorObjectRegistry &fromRegistry, ZigZagElliotMonitorLayout &fromLayout,
            const string fromPrefix, const bool fromDetailView) {
        this.registry = GetPointer(fromRegistry);
        this.layout = GetPointer(fromLayout);
        this.objectPrefix = fromPrefix;
        this.detailView = fromDetailView;
    }

    /**
     * 表示モードに対応する判定情報と、両モードで共通の波動・通貨強弱を描画する。
     */
    void draw(const string fromRowPrefix, const int fromTop, ZigZagElliotMonitorSymbolState *fromState,
            const bool fromActive, const bool fromFresh, const datetime fromTargetBarTime, const string fromTooltip) {
        datetime currentM5BarTime = (datetime)((long)fromTargetBarTime
            - (long)fromTargetBarTime % 300);
        if (this.detailView) {
            this.drawEntryDetailCells(fromRowPrefix, fromTop, fromState.result, fromFresh, fromTooltip);
        } else {
            this.drawDirectionCells(fromRowPrefix, fromTop, fromState, fromActive, fromTargetBarTime);
            this.drawChartStatusCells(fromRowPrefix, fromTop, fromState, fromTooltip);
        }

        this.drawWaveCell(fromRowPrefix, fromTop, fromState, fromActive, fromTargetBarTime);
        this.drawStrengthCell(fromRowPrefix, fromTop, fromState, fromActive, true, currentM5BarTime, this.detailView && !fromFresh);
        this.drawStrengthCell(fromRowPrefix, fromTop, fromState, fromActive, false, currentM5BarTime, this.detailView && !fromFresh);
    }

    /**
     * 表示範囲から外れた行のオブジェクトだけを削除する。
     */
    void removeRow(const int fromRowIndex) {
        string rowPrefix = this.objectPrefix + "Row" + IntegerToString(fromRowIndex);
        this.registry.removeObject(rowPrefix + "Background");
        this.registry.removeObject(rowPrefix + "No");
        for (int i = 0; i < 7; i++) {
            this.registry.removeObject(rowPrefix + "Column" + IntegerToString(i));
        }

        this.registry.removeObject(rowPrefix + "Column8");
        this.registry.removeObject(rowPrefix + "Column3Delta");
        this.registry.removeObject(rowPrefix + "Column4Delta");
        this.removeWaveParts("Row" + IntegerToString(fromRowIndex));
        for (int i = 9; i < 14; i++) {
            this.registry.removeObject(rowPrefix + "Column" + IntegerToString(i));
        }
    }

private:
    /** 一覧と共用する描画先。 */
    DrawMonitorObjectRegistry *registry;

    /** 現在の列位置と幅。 */
    ZigZagElliotMonitorLayout *layout;

    /** オブジェクト名の接頭辞。 */
    string objectPrefix;

    /** 判定の詳細表示。 */
    bool detailView;

    /**
     * 監視一覧の直近成立時刻と直近のチャート表示結果を描画する。
     */
    void drawChartStatusCells(const string fromRowPrefix, const int fromTop,
            ZigZagElliotMonitorSymbolState *fromState, const string fromTooltip) {
        string chartText = fromState.chartStatus.getText();
        if (chartText == "") {
            chartText = "—";
            if (fromState.lastEntryTime > 0 || fromState.result.status == ZIGZAG_MONITOR_ENTRY) {
                chartText = "未表示";
            }
        }

        color entryTimeColor = C'158,170,185';
        if (fromState.lastEntryTime > 0) {
            entryTimeColor = clrHotPink;
            if (fromState.lastEntryIsBuy) {
                entryTimeColor = clrAqua;
            }
        }

        this.registry.drawLabel(fromRowPrefix + "Column5", this.layout.columnLeft[5], fromTop,
            this.layout.columnWidth[5] - 5, this.layout.bodyFontSize, entryTimeColor,
            MonitorTimeFormatter::formatJapanTime(fromState.lastEntryTime), fromTooltip);
        this.registry.drawLabel(fromRowPrefix + "Column6", this.layout.columnLeft[6], fromTop,
            this.layout.columnWidth[6] - 5, this.layout.bodyFontSize, C'201,211,222', chartText, fromTooltip);
    }

    /**
     * 採用した方向と、戦略の評価が到達した監視足の条件の値を描画する。
     */
    void drawEntryDetailCells(const string fromRowPrefix, const int fromTop,
            const ZigZagElliotMonitorResult &fromResult, const bool fromFresh, const string fromTooltip) {
        string direction = "—";
        color directionColor = C'119,132,148';
        if (fromResult.waves.adopted) {
            direction = "SELL";
            if (fromResult.isBuy) {
                direction = "BUY";
            }

            if (fromResult.waves.correctionTimeFrame != PERIOD_CURRENT) {
                string correction = AlertCorrectionTimeFrame::label(fromResult.waves.correctionTimeFrame,
                    fromResult.waves.secondCorrectionTimeFrame);
                direction += "（" + correction + "補正）";
            }

            if (fromFresh) {
                directionColor = clrHotPink;
                if (fromResult.isBuy) {
                    directionColor = clrAqua;
                }
            }
        }

        this.registry.drawLabel(fromRowPrefix + "Column2", this.layout.columnLeft[2], fromTop,
            this.layout.columnWidth[2] - 5, this.layout.bodyFontSize, directionColor, direction,
            MonitorEntryFormatter::getDetailDirectionTooltip(fromResult.directions, direction) + "\n" + fromTooltip);

        this.drawEntryValue(fromRowPrefix, 9, fromTop, fromFresh,
            fromResult.details.gmmaTrendEvaluated(), fromResult.details.gmmaTrendMatched(),
            MonitorStrengthFormatter::formatRankGap(fromResult.details.gmmaTrendCount),
            ZigZagElliotEntryText::gmmaRule(_Period, true), fromTooltip);
        this.drawEntryValue(fromRowPrefix, 10, fromTop, fromFresh,
            fromResult.details.gmmaCrossEvaluated(), fromResult.details.gmmaCrossMatched(),
            MonitorStrengthFormatter::formatRankGap(fromResult.details.gmmaCrossCount),
            ZigZagElliotEntryText::gmmaRule(_Period, false), fromTooltip);

        string zigZagText = "追加中";
        if (fromResult.details.zigZagMatched()) {
            zigZagText = "確定";
        }

        this.drawEntryValue(fromRowPrefix, 6, fromTop, fromFresh,
            fromResult.details.zigZagEvaluated(), fromResult.details.zigZagMatched(), zigZagText,
            MonitorFrame::label() + "の最新ZigZagポイント", fromTooltip);
        this.drawEntryValue(fromRowPrefix, 5, fromTop, fromFresh,
            fromResult.details.spreadEvaluated(), fromResult.details.spreadMatched(),
            DoubleToString(fromResult.details.spreadPips, 1), "判定時のスプレッド（上限" + DoubleToString(MonitorFrame::spreadLimit(), 0) + " pips）", fromTooltip);
    }

    /**
     * 未評価をダッシュで示し、現在足で実際に評価して未達だった値を強調する。
     */
    void drawEntryValue(const string fromRowPrefix, const int fromColumn, const int fromTop,
            const bool fromFresh, const bool fromEvaluated, const bool fromMatched, const string fromValue,
            const string fromDescription, const string fromTooltip) {
        string text = "—";
        string detail = "未評価";
        color valueColor = C'119,132,148';
        if (fromEvaluated) {
            text = fromValue;
            detail = text;
            if (fromFresh) {
                valueColor = clrWhiteSmoke;
                if (!fromMatched) {
                    valueColor = clrOrange;
                }
            }
        }

        this.registry.drawLabel(fromRowPrefix + "Column" + IntegerToString(fromColumn), this.layout.columnLeft[fromColumn],
            fromTop, this.layout.columnWidth[fromColumn] - 5, this.layout.bodyFontSize, valueColor, text,
            fromDescription + "：" + detail + "\n" + fromTooltip);
    }

    /**
     * 補正前のD1から監視足までの方向を、成立状態と独立して表示する。
     */
    void drawDirectionCells(const string fromRowPrefix, const int fromTop,
            ZigZagElliotMonitorSymbolState *fromState, const bool fromActive,
            const datetime fromCurrentBarTime) {
        int directionColumns[6] = {2, 9, 10, 11, 12, 13};
        ENUM_TIMEFRAMES timeFrames[6] = {PERIOD_D1, PERIOD_H4, PERIOD_H1, PERIOD_M15, PERIOD_M5, PERIOD_M1};
        bool fresh = !fromActive && fromCurrentBarTime > 0
            && fromState.result.directions.targetBarTime == fromCurrentBarTime;
        for (int i = 0; i < MonitorFrame::directionCount(); i++) {
            ZigZagElliotMonitorDirectionInfo directionInfo = fromState.result.directions.items[i];
            bool available = fromState.result.directions.analyzed && directionInfo.available
                && directionInfo.timeFrame == timeFrames[i];
            string text = "—";
            color directionColor = C'119,132,148';
            if (available) {
                text = "SELL";
                if (directionInfo.isBuy) {
                    text = "BUY";
                }

                if (directionInfo.corrected && directionInfo.adoptedAvailable
                        && directionInfo.isBuy != directionInfo.adoptedIsBuy) {
                    text += "補";
                }

                if (fresh) {
                    directionColor = clrHotPink;
                    if (directionInfo.isBuy) {
                        directionColor = clrAqua;
                    }
                }
            }

            int columnIndex = directionColumns[i];
            this.registry.drawLabel(fromRowPrefix + "Column" + IntegerToString(columnIndex),
                this.layout.columnLeft[columnIndex], fromTop, this.layout.columnWidth[columnIndex] - 5,
                this.layout.bodyFontSize, directionColor, text,
                MonitorEntryFormatter::getDirectionTooltip(fromState, directionInfo, timeFrames[i], fromActive,
                    fromCurrentBarTime));
        }
    }

    /**
     * 上位足と監視足の採用波動を、各足の方向色で同じ論理列内へ表示する。
     * 狭い列と未分析・未採用は単一セルにし、全文をツールチップへ残す。
     */
    void drawWaveCell(const string fromRowPrefix, const int fromTop,
            ZigZagElliotMonitorSymbolState *fromState, const bool fromActive,
            const datetime fromCurrentBarTime) {
        int cellWidth = (int)MathMax(0, this.layout.columnWidth[8] - 5);
        string tooltip = MonitorWaveFormatter::getWaveTooltip(fromState, fromActive, fromCurrentBarTime);
        string fullText = MonitorWaveFormatter::getWaveCellText(fromState.result.waves);
        if (this.detailView && !fromState.result.waves.analyzed) {
            fullText = "—";
        }

        bool fresh = !fromActive && fromCurrentBarTime > 0
            && fromState.result.waves.targetBarTime == fromCurrentBarTime;
        if (!fromState.result.waves.analyzed || !fromState.result.waves.adopted
                || cellWidth < this.layout.bodyFontSize * 8) {
            this.removeWaveParts(fromRowPrefix);
            this.registry.drawLabel(fromRowPrefix + "Column8", this.layout.columnLeft[8], fromTop,
                cellWidth, this.layout.bodyFontSize, C'119,132,148', fullText, tooltip);

            return;
        }

        this.registry.removeObject(this.objectPrefix + fromRowPrefix + "Column8");
        bool corrected = fromState.result.waves.correctionTimeFrame != PERIOD_CURRENT;
        int correctionWidth = 0;
        if (corrected) {
            correctionWidth = this.layout.bodyFontSize * 2;
        }

        int separatorWidth = this.layout.bodyFontSize + 4;
        int waveWidth = cellWidth - separatorWidth - correctionWidth;
        int upperWidth = waveWidth / 2;
        int currentWidth = waveWidth - upperWidth;
        int separatorLeft = this.layout.columnLeft[8] + upperWidth;
        int currentLeft = separatorLeft + separatorWidth;
        this.registry.drawLabel(fromRowPrefix + "Column8Upper", this.layout.columnLeft[8], fromTop,
            upperWidth, this.layout.bodyFontSize, MonitorWaveFormatter::getWaveColor(fromState.result.waves.upper, fresh),
            MonitorWaveFormatter::getWaveText(fromState.result.waves.upper), tooltip);
        this.registry.drawLabel(fromRowPrefix + "Column8Separator", separatorLeft, fromTop,
            separatorWidth, this.layout.bodyFontSize, C'119,132,148', "/", tooltip);
        this.registry.drawLabel(fromRowPrefix + "Column8Current", currentLeft, fromTop,
            currentWidth, this.layout.bodyFontSize, MonitorWaveFormatter::getWaveColor(fromState.result.waves.current, fresh),
            MonitorWaveFormatter::getWaveText(fromState.result.waves.current), tooltip);
        if (corrected) {
            color correctionColor = C'119,132,148';
            if (fresh) {
                correctionColor = clrGold;
            }

            this.registry.drawLabel(fromRowPrefix + "Column8Correction", currentLeft + currentWidth, fromTop,
                correctionWidth, this.layout.bodyFontSize, correctionColor, "補", tooltip);
        } else {
            this.registry.removeObject(this.objectPrefix + fromRowPrefix + "Column8Correction");
        }
    }

    /**
     * 順位差・判定方向の右に直近の変化時点の増減を別色で並べる。
     * 文字幅を測って配置し、列幅を超える部分は省略して全文をツールチップへ残す。
     */
    void drawStrengthCell(const string fromRowPrefix, const int fromTop,
            ZigZagElliotMonitorSymbolState *fromState, const bool fromActive,
            const bool fromLongMedium, const datetime fromCurrentM5BarTime, const bool fromPreviousEvaluation) {
        int columnIndex = 3;
        if (!fromLongMedium) {
            columnIndex = 4;
        }

        string suffix = fromRowPrefix + "Column" + IntegerToString(columnIndex);
        int cellWidth = (int)MathMax(0, this.layout.columnWidth[columnIndex] - 5);
        string text = MonitorStrengthFormatter::getStrengthText(fromState.result.strength, fromLongMedium, fromCurrentM5BarTime);
        string tooltip = MonitorStrengthFormatter::getStrengthTooltip(fromState.result.strength, fromState.canonicalSymbolName,
            fromActive, fromLongMedium, fromCurrentM5BarTime);
        string changeText = MonitorStrengthFormatter::getStrengthChangeText(fromState.result.strength, fromLongMedium);
        bool showPullback = fromState.result.status == ZIGZAG_MONITOR_ENTRY;
        if (this.detailView) {
            showPullback = fromState.result.details.longMediumPullback && !fromPreviousEvaluation;
        }

        if (_Period == PERIOD_M1 && fromLongMedium && !fromActive && showPullback
                && fromState.result.strength.targetM5BarTime == fromCurrentM5BarTime
                && (this.detailView || fromState.result.strength.longMediumGapDirection.isM1LongMediumPullbackAllowed(fromState.result.isBuy))) {
            tooltip = fromState.result.strength.longMediumGapDirection.getM1LongMediumPullbackText() + "\n" + tooltip;
            if (this.detailView) {
                changeText += "※";
            }
        }

        int rankWidth = cellWidth;
        int changeWidth = 0;
        if (fromState.result.strength.hasRanks(fromLongMedium)) {
            int measuredWidth = this.registry.measureTextWidth(text, this.layout.bodyFontSize);
            if (measuredWidth >= 0) {
                rankWidth = (int)MathMin(cellWidth, measuredWidth + 1);
                changeWidth = cellWidth - rankWidth;
            }
        }

        color rankColor = MonitorStrengthFormatter::getStrengthColor(fromState.result.strength, fromLongMedium, fromCurrentM5BarTime);
        color changeColor = MonitorStrengthFormatter::getStrengthChangeColor(fromState.result.strength, fromLongMedium, fromCurrentM5BarTime);
        if (fromPreviousEvaluation) {
            rankColor = C'119,132,148';
            changeColor = C'119,132,148';
        }

        this.registry.drawLabel(suffix, this.layout.columnLeft[columnIndex], fromTop, rankWidth, this.layout.bodyFontSize, rankColor, text, tooltip);
        if (changeWidth > 0) {
            this.registry.drawLabel(suffix + "Delta", this.layout.columnLeft[columnIndex] + rankWidth,
                fromTop, changeWidth, this.layout.bodyFontSize, changeColor, changeText, tooltip);
        } else {
            this.registry.removeObject(this.objectPrefix + suffix + "Delta");
        }
    }

    /**
     * 単一セルへの切替えや行削除時に、分割表示の波動ラベルを消去する。
     *
     * @param fromRowPrefix 固有接頭辞を含まない行名。
     */
    void removeWaveParts(const string fromRowPrefix) {
        string wavePrefix = this.objectPrefix + fromRowPrefix + "Column8";
        this.registry.removeObject(wavePrefix + "Upper");
        this.registry.removeObject(wavePrefix + "Separator");
        this.registry.removeObject(wavePrefix + "Current");
        this.registry.removeObject(wavePrefix + "Correction");
    }
};

#endif // MSTNG_DRAW_MONITOR_CELLS_MQH
