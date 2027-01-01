//+------------------------------------------------------------------+
//|                                    CurrencyStrengthRankLabel.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_RANK_LABEL_MQH
#define MSTNG_CURRENCY_STRENGTH_RANK_LABEL_MQH

#include <Mstng\Draw\Chart\ChartRedrawRequest.mqh>
#include <Mstng\Draw\Strength\Label\CurrencyStrengthRankLabelStyle.mqh>

/**
 * 右上の順位ラベル1個の生成・差分反映と削除を管理する。
 * オブジェクト名と表示仕様は各ラベルが指定する。
 */
class CurrencyStrengthRankLabel {
public:
    /**
     * 描画先と固定位置を設定する。
     */
    void initialize(const long fromChartId, const string fromName, const int fromTop,
            const int fromFontSize, ChartRedrawRequest *fromRedrawRequest) {
        this.chartId = fromChartId;
        this.objectName = fromName;
        this.top = fromTop;
        this.fontSize = fromFontSize;
        this.redrawRequest = fromRedrawRequest;
        this.reset();
    }

    /**
     * 同じ表示なら変更を省く。期間名は同一内容でも存在を確認して欠落時に復元する。
     */
    bool draw(const int fromSubWindow, const string fromText, const color fromColor,
            const bool fromCheckExistence = false, const bool fromUseTooltip = false,
            const string fromTooltip = "") {
        if (fromSubWindow <= 0 || fromText == "") {
            return false;
        }

        bool unchanged = this.lastSubWindow == fromSubWindow
            && this.textReady && this.lastText == fromText
            && this.colorReady && this.lastColor == fromColor
            && (!fromUseTooltip || (this.tooltipReady && this.lastTooltip == fromTooltip));
        if (unchanged && !fromCheckExistence) {
            return true;
        }

        int objectWindow = ObjectFind(this.chartId, this.objectName);
        if (unchanged && objectWindow == fromSubWindow) {
            return true;
        }

        if (this.redrawRequest != NULL) {
            this.redrawRequest.request();
        }

        if (objectWindow != fromSubWindow || this.lastSubWindow != fromSubWindow) {
            this.reset();
            if (!this.prepare(fromSubWindow, objectWindow)) {
                return false;
            }

            this.lastSubWindow = fromSubWindow;
        }

        // 失敗した項目だけを次回再試行する。
        if (!this.colorReady || this.lastColor != fromColor) {
            this.colorReady = ObjectSetInteger(this.chartId, this.objectName, OBJPROP_COLOR, fromColor);
            if (this.colorReady) {
                this.lastColor = fromColor;
            }
        }

        if (!this.textReady || this.lastText != fromText) {
            this.textReady = ObjectSetString(this.chartId, this.objectName, OBJPROP_TEXT, fromText);
            if (this.textReady) {
                this.lastText = fromText;
            }
        }

        if (fromUseTooltip && (!this.tooltipReady || this.lastTooltip != fromTooltip)) {
            this.tooltipReady = ObjectSetString(this.chartId, this.objectName, OBJPROP_TOOLTIP, fromTooltip);
            if (this.tooltipReady) {
                this.lastTooltip = fromTooltip;
            }
        }

        if (this.redrawRequest == NULL) {
            ChartRedraw(this.chartId);
        }

        return this.textReady && this.colorReady && (!fromUseTooltip || this.tooltipReady);
    }

    /**
     * オブジェクトを削除し、呼び出し元の再描画方式に合わせる。
     */
    void clear(const bool fromRedrawImmediately = true) {
        if (this.redrawRequest != NULL) {
            this.redrawRequest.request();
        }

        ObjectDelete(this.chartId, this.objectName);
        this.reset();
        if (this.redrawRequest == NULL && fromRedrawImmediately) {
            ChartRedraw(this.chartId);
        }
    }

private:
    /** 描画先チャート。 */
    long chartId;

    /** オブジェクト名。 */
    string objectName;

    /** 上端からの距離。 */
    int top;

    /** 文字サイズ。 */
    int fontSize;

    /** 再描画の集約先。 */
    ChartRedrawRequest *redrawRequest;

    /** 固定属性を設定した表示先。 */
    int lastSubWindow;

    /** 反映済みの文字列。 */
    string lastText;

    /** 反映済みの色。 */
    color lastColor;

    /** 反映済みのツールチップ。 */
    string lastTooltip;

    /** 文字列の反映に成功した場合true。 */
    bool textReady;

    /** 色の反映に成功した場合true。 */
    bool colorReady;

    /** ツールチップの反映に成功した場合true。 */
    bool tooltipReady;

    /**
     * 表示先が変わった場合は元のラベルを削除してから再生成する。
     */
    bool prepare(const int fromSubWindow, const int fromObjectWindow) {
        if (fromObjectWindow != fromSubWindow) {
            if (fromObjectWindow >= 0 && !ObjectDelete(this.chartId, this.objectName)) {
                return false;
            }

            if (!ObjectCreate(this.chartId, this.objectName, OBJ_LABEL, fromSubWindow, 0, 0)) {
                return false;
            }
        }

        return CurrencyStrengthRankLabelStyle::configure(this.chartId, this.objectName, this.top, this.fontSize);
    }

    /**
     * 固定属性と差分反映の状態を無効にする。
     */
    void reset() {
        this.lastSubWindow = -1;
        this.textReady = false;
        this.colorReady = false;
        this.tooltipReady = false;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_RANK_LABEL_MQH
