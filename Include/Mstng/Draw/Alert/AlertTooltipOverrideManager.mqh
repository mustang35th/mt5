//+------------------------------------------------------------------+
//|                                  AlertTooltipOverrideManager.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ALERT_TOOLTIP_OVERRIDE_MANAGER_MQH
#define MSTNG_ALERT_TOOLTIP_OVERRIDE_MANAGER_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>

/**
 * 通常ラベルへ設定したツールチップの所有情報。
 */
struct ZigZagElliotAlertTooltipOverride {
    /** 通常ラベル名。 */
    string objectName;

    /** 解除時に戻すツールチップ。 */
    string originalTooltip;

    /** 最後に設定に成功したツールチップ。 */
    string appliedTooltip;

    /** 今回最後に要求された保存ツールチップ。 */
    string requestedTooltip;

    /** 今回の描画で通常ラベルの代わりに使用した場合true。 */
    bool used;
};

/**
 * 保存アラートと重なる通常ラベルだけに一時的なツールチップを適用する。
 * 他の処理による変更は上書きせず、復元できなかったラベルは次回も確認する。
 */
class AlertTooltipOverrideManager {
public:
    /**
     * 通常ラベルの表示先を保持する。
     */
    AlertTooltipOverrideManager(const long fromChartId) {
        this.chartId = fromChartId;
    }

    /**
     * 今回の描画で引き続き使用するラベルを選び直す。
     */
    void begin() {
        for (int i = 0; i < ArraySize(this.tooltipOverrides); i++) {
            this.tooltipOverrides[i].used = false;
        }
    }

    /**
     * 適用中・復元待ちのラベルがなければtrue。
     */
    bool isEmpty() {
        return ArraySize(this.tooltipOverrides) == 0;
    }

    /**
     * 元のツールチップを一度だけ保持して、保存時点の情報へ切り替える。
     */
    void overrideTooltip(const string fromName, const string fromTooltip) {
        int index = -1;
        for (int i = 0; i < ArraySize(this.tooltipOverrides); i++) {
            if (this.tooltipOverrides[i].objectName == fromName) {
                index = i;
                break;
            }
        }

        if (index < 0) {
            index = ArraySize(this.tooltipOverrides);
            if (ArrayResize(this.tooltipOverrides, index + 1) != index + 1) {
                return;
            }

            this.tooltipOverrides[index].objectName = fromName;
            this.tooltipOverrides[index].originalTooltip = DrawSyncTiming::objectString(this.chartId, fromName, OBJPROP_TOOLTIP);
            this.tooltipOverrides[index].appliedTooltip = "";
        }

        this.tooltipOverrides[index].used = true;
        this.tooltipOverrides[index].requestedTooltip = fromTooltip;
    }

    /**
     * 通常ラベルへ最後の要求だけを反映し、今回重複しなかったラベルは元に戻す。
     * 他の描画処理による変更は復元時に上書きしない。
     */
    void finishTooltipOverrides() {
        int count = 0;
        for (int i = 0; i < ArraySize(this.tooltipOverrides); i++) {
            bool keep = this.tooltipOverrides[i].used;
            if (keep) {
                string currentTooltip = DrawSyncTiming::objectString(this.chartId,
                    this.tooltipOverrides[i].objectName, OBJPROP_TOOLTIP);
                if (currentTooltip != this.tooltipOverrides[i].appliedTooltip) {
                    this.tooltipOverrides[i].originalTooltip = currentTooltip;
                }

                if (currentTooltip == this.tooltipOverrides[i].requestedTooltip
                        || ObjectSetString(this.chartId, this.tooltipOverrides[i].objectName, OBJPROP_TOOLTIP,
                            this.tooltipOverrides[i].requestedTooltip)) {
                    this.tooltipOverrides[i].appliedTooltip = this.tooltipOverrides[i].requestedTooltip;
                }
            } else if (DrawSyncTiming::findObject(this.chartId, this.tooltipOverrides[i].objectName) >= 0
                    && DrawSyncTiming::objectString(this.chartId, this.tooltipOverrides[i].objectName, OBJPROP_TOOLTIP)
                        == this.tooltipOverrides[i].appliedTooltip) {
                keep = !ObjectSetString(this.chartId, this.tooltipOverrides[i].objectName, OBJPROP_TOOLTIP,
                    this.tooltipOverrides[i].originalTooltip);
            }

            if (keep) {
                this.tooltipOverrides[count] = this.tooltipOverrides[i];
                count++;
            }
        }

        ArrayResize(this.tooltipOverrides, count);
    }

private:
    /** 通常ラベルの表示先。 */
    long chartId;

    /** 通常ラベルへ設定したツールチップ。 */
    ZigZagElliotAlertTooltipOverride tooltipOverrides[];
};

#endif // MSTNG_ALERT_TOOLTIP_OVERRIDE_MANAGER_MQH
