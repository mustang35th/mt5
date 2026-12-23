//+------------------------------------------------------------------+
//|                                   CurrencyStrengthRankLabels.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_RANK_LABELS_MQH
#define MSTNG_CURRENCY_STRENGTH_RANK_LABELS_MQH

#include <Mstng\Constant\ConstantCurrency.mqh>
#include <Mstng\Draw\Info\DrawZigZagElliotInfoLayout.mqh>
#include <Mstng\Draw\Strength\CurrencyStrengthDecisionFormatter.mqh>
#include <Mstng\Draw\Strength\PairRank\CurrencyStrengthRankLayout.mqh>
#include <Mstng\Draw\Strength\PairRank\CurrencyStrengthRankRedrawState.mqh>
#include <Mstng\Strength\CurrencyStrengthCalculationProfile.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthPairRankInfo.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * 順位パネル内のラベルの生成、再配置、文言と色の差分更新を担当する。
 */
class CurrencyStrengthRankLabels {
public:
    /**
     * 各表示で共通となるフォント・配色と判定表示の書式を準備する。
     */
    void initialize(CurrencyStrengthRankLayout *fromLayout, CurrencyStrengthRankRedrawState *fromState,
            const CurrencyStrengthVoteWeightMode fromVoteWeightMode, const ENUM_TIMEFRAMES fromChartPeriod) {
        this.layout = fromLayout;
        this.state = fromState;
        this.calculationModeText =
            CurrencyStrengthCalculationProfile::getVoteWeightModeText(
                fromVoteWeightMode
            );
        this.decisionReady = false;
        this.lastDecisionText = "";
        this.lastDecisionColor = clrNONE;
        this.lastDecisionTooltip = "";
        this.fontName = "MS Gothic";
        this.titleFontSize = 15;
        this.bodyFontSize = 15;
        this.headerColor = C'180,180,180';
        this.mutedColor = C'130,130,130';
        this.warningColor = clrGold;
        this.decisionFormatter.configure(fromChartPeriod, this.mutedColor, this.warningColor);
        this.errorColor = clrTomato;
    }

    /**
     * チャート上のオブジェクトを破棄した後に判定文字を再設定する。
     */
    void invalidate() {
        this.decisionReady = false;
    }

    /**
     * 表示順を維持してラベルを作成する。失敗時の一括削除は呼出元が行う。
     */
    bool create() {
        if (!this.createLabel(
            "SourceBadge",
            this.layout.panelWidth,
            5,
            this.bodyFontSize,
            this.mutedColor,
            "-",
            ANCHOR_RIGHT_UPPER
        )) {
            return false;
        }

        if (!this.createLabel(
            "Decision",
            0,
            5,
            this.titleFontSize,
            this.mutedColor,
            "NO DATA"
        )) {
            return false;
        }

        if (!this.createLabel(
            "StateBadge",
            this.layout.panelWidth,
            this.layout.getModeBadgeTopOffset(),
            this.bodyFontSize,
            this.mutedColor,
            " ",
            ANCHOR_RIGHT_UPPER
        )) {
            return false;
        }

        string longMediumHeader = "長中期";
        string mediumShortHeader = "中短期";
        if (this.decisionFormatter.isM15()) {
            longMediumHeader = "長中期差2/端";
            mediumShortHeader = "中短期(参考)";
        }

        if (!this.createLabel(
            "LongMediumHeader",
            this.layout.getColumnCenter(true),
            28,
            this.bodyFontSize,
            this.headerColor,
            longMediumHeader,
            ANCHOR_UPPER
        )) {
            return false;
        }

        if (!this.createLabel(
            "MediumShortHeader",
            this.layout.getColumnCenter(false),
            28,
            this.bodyFontSize,
            this.headerColor,
            mediumShortHeader,
            ANCHOR_UPPER
        )) {
            return false;
        }

        if (!this.createLabel(
            "LongMediumSignal",
            this.layout.getColumnCenter(true),
            47,
            this.bodyFontSize,
            this.mutedColor,
            "-",
            ANCHOR_UPPER
        )) {
            return false;
        }

        if (!this.createLabel(
            "MediumShortSignal",
            this.layout.getColumnCenter(false),
            47,
            this.bodyFontSize,
            this.mutedColor,
            "-",
            ANCHOR_UPPER
        )) {
            return false;
        }

        if (!this.createLabel(
            "BaseLongMediumRank",
            this.layout.getColumnCenter(true),
            this.layout.rankTopOffset,
            this.bodyFontSize,
            this.mutedColor,
            "-",
            ANCHOR_UPPER
        )) {
            return false;
        }

        if (!this.createLabel(
            "BaseMediumShortRank",
            this.layout.getColumnCenter(false),
            this.layout.rankTopOffset,
            this.bodyFontSize,
            this.mutedColor,
            "-",
            ANCHOR_UPPER
        )) {
            return false;
        }

        if (!this.createLabel(
            "QuoteLongMediumRank",
            this.layout.getColumnCenter(true),
            this.layout.rankTopOffset + this.layout.rankRowHeight,
            this.bodyFontSize,
            this.mutedColor,
            "-",
            ANCHOR_UPPER
        )) {
            return false;
        }

        if (!this.createLabel(
            "QuoteMediumShortRank",
            this.layout.getColumnCenter(false),
            this.layout.rankTopOffset + this.layout.rankRowHeight,
            this.bodyFontSize,
            this.mutedColor,
            "-",
            ANCHOR_UPPER
        )) {
            return false;
        }

        if (!this.createLabel(
            "M5BarTimeTitle",
            0,
            this.layout.getM5BarTimeTopOffset(),
            DrawZigZagElliotInfoLayout::getTimeFontSize(),
            this.mutedColor,
            "M5"
        )) {
            return false;
        }

        if (!this.createLabel(
            "M5BarTime",
            this.layout.getM5BarTimeLeftOffset(),
            this.layout.getM5BarTimeTopOffset(),
            DrawZigZagElliotInfoLayout::getTimeFontSize(),
            this.mutedColor,
            "-"
        )) {
            return false;
        }

        if (!this.createLabel(
            "ModeBadgeTitle",
            0,
            this.layout.getModeBadgeTopOffset(),
            this.bodyFontSize - 3,
            this.headerColor,
            "方式"
        )) {
            return false;
        }

        if (!this.createLabel(
            "ModeBadge",
            this.layout.getModeBadgeLeftOffset(),
            this.layout.getModeBadgeTopOffset(),
            this.bodyFontSize - 3,
            this.headerColor,
            this.calculationModeText
        )) {
            return false;
        }

        return true;
    }

    /**
     * 順位と各見出しの位置を揃える。
     */
    void reposition() {
        this.setLabelPosition("Decision", 0, 5);
        this.setLabelPosition("StateBadge", this.layout.panelWidth, this.layout.getModeBadgeTopOffset());
        this.setLabelPosition("SourceBadge", this.layout.panelWidth, 5);
        this.setLabelPosition("LongMediumHeader", this.layout.getColumnCenter(true), 28);
        this.setLabelPosition("MediumShortHeader", this.layout.getColumnCenter(false), 28);
        this.setLabelPosition("LongMediumSignal", this.layout.getColumnCenter(true), 47);
        this.setLabelPosition("MediumShortSignal", this.layout.getColumnCenter(false), 47);
        this.repositionRankColumns();
        this.setLabelPosition(
            "M5BarTimeTitle",
            0,
            this.layout.getM5BarTimeTopOffset()
        );
        this.setLabelPosition(
            "M5BarTime",
            this.layout.getM5BarTimeLeftOffset(),
            this.layout.getM5BarTimeTopOffset()
        );
        this.setLabelPosition(
            "ModeBadgeTitle",
            0,
            this.layout.getModeBadgeTopOffset()
        );
        this.setLabelPosition(
            "ModeBadge",
            this.layout.getModeBadgeLeftOffset(),
            this.layout.getModeBadgeTopOffset()
        );
    }

    /**
     * 取得済みの順位と方向判定を描画する。
     */
    bool drawRanks(CurrencyStrengthExecutionInfo &fromInfo) {
        CurrencyStrengthPairRankInfo pairRankInfo = fromInfo.pairRankInfo;
        int longMediumDifference = fromInfo.getLongMediumRankDifference();
        int mediumShortDifference = fromInfo.getMediumShortRankDifference();

        this.updateSourceBadge(fromInfo.sourceMode);
        this.setLabelText(
            "ModeBadge",
            this.calculationModeText,
            this.headerColor
        );
        if (!this.updateDecision(fromInfo)) {
            return false;
        }

        this.setLabelText(
            "LongMediumSignal",
            this.decisionFormatter.formatSignal(longMediumDifference),
            this.decisionFormatter.getSignalColor(longMediumDifference)
        );
        this.setLabelText(
            "MediumShortSignal",
            this.decisionFormatter.formatSignal(mediumShortDifference),
            this.decisionFormatter.getSignalColor(mediumShortDifference)
        );
        this.updateRankColumn(
            "BaseLongMediumRank",
            "QuoteLongMediumRank",
            this.layout.getColumnCenter(true),
            pairRankInfo.baseCurrency,
            pairRankInfo.baseLongMediumTermAverageRank,
            pairRankInfo.quoteCurrency,
            pairRankInfo.quoteLongMediumTermAverageRank
        );
        this.updateRankColumn(
            "BaseMediumShortRank",
            "QuoteMediumShortRank",
            this.layout.getColumnCenter(false),
            pairRankInfo.baseCurrency,
            pairRankInfo.baseMediumShortTermAverageRank,
            pairRankInfo.quoteCurrency,
            pairRankInfo.quoteMediumShortTermAverageRank
        );

        return true;
    }

    /**
     * 接続線の反映後に時刻と遅延表示を更新する。
     */
    void drawTime(CurrencyStrengthExecutionInfo &fromInfo) {
        string m5BarTimeText = this.formatM5BarTime(fromInfo.pairRankInfo);

        this.setLabelText("M5BarTime", m5BarTimeText, this.mutedColor);

        if (fromInfo.targetM5BarTime > 0
                && fromInfo.pairRankInfo.m5BarTime != fromInfo.targetM5BarTime) {
            this.setLabelText("StateBadge", "STALE", this.warningColor);
        } else {
            this.setLabelText("StateBadge", " ", this.mutedColor);
        }
    }

    /**
     * 取得前の通貨名と欠測表示を描画する。
     */
    bool drawUnavailable(const string fromBaseCurrency, const string fromQuoteCurrency) {
        this.setLabelText("SourceBadge", "-", this.mutedColor);
        this.setLabelText(
            "ModeBadge",
            this.calculationModeText,
            this.headerColor
        );
        if (!this.setDecision("NO DATA", this.mutedColor,
                "通貨強弱の順位を取得できません。READY／WATCHは判定しません。")) {
            return false;
        }

        this.setLabelText("StateBadge", " ", this.mutedColor);
        this.setLabelText("LongMediumSignal", "-", this.mutedColor);
        this.setLabelText("MediumShortSignal", "-", this.mutedColor);
        this.updateRankColumn(
            "BaseLongMediumRank",
            "QuoteLongMediumRank",
            this.layout.getColumnCenter(true),
            fromBaseCurrency,
            0,
            fromQuoteCurrency,
            0
        );
        this.updateRankColumn(
            "BaseMediumShortRank",
            "QuoteMediumShortRank",
            this.layout.getColumnCenter(false),
            fromBaseCurrency,
            0,
            fromQuoteCurrency,
            0
        );
        this.setLabelText("M5BarTime", "-", this.mutedColor);

        return true;
    }

    /**
     * 取得エラー時は前回値の有無によって表示を切り替える。
     */
    bool drawError() {
        string errorText = "ERROR";

        if (this.state.hasRankData) {
            errorText = "ERR 前回値";
            if (!this.updateDecision(this.state.lastExecutionInfo, true)) {
                return false;
            }
        } else if (!this.setDecision("NO DATA", this.mutedColor,
                "ERROR：通貨強弱の取得に失敗しました。READY／WATCHは判定しません。")) {
            return false;
        }

        this.setLabelText("StateBadge", errorText, this.errorColor);

        return true;
    }

private:
    /** 所有元の順位パネルと共有する配置。 */
    CurrencyStrengthRankLayout *layout;

    /** 所有元が保持する直近の表示内容。 */
    CurrencyStrengthRankRedrawState *state;

    /** 判定ラベルの文字・色・説明を反映済みの場合true。 */
    bool decisionReady;

    /** 最後に反映した判定文字。 */
    string lastDecisionText;

    /** 最後に反映した判定色。 */
    color lastDecisionColor;

    /** 最後に反映した判定理由。 */
    string lastDecisionTooltip;

    /** 順位の判定文・色・ツールチップの組み立て。 */
    CurrencyStrengthDecisionFormatter decisionFormatter;

    /** 投票ウェイト方式の表示文字列。 */
    string calculationModeText;

    /** 表示フォント名。 */
    string fontName;

    /** タイトル文字サイズ。 */
    int titleFontSize;

    /** 本文文字サイズ。 */
    int bodyFontSize;

    /** 列ヘッダー文字色。 */
    color headerColor;

    /** 補助文字色。 */
    color mutedColor;

    /** 警告文字色。 */
    color warningColor;

    /** エラー文字色。 */
    color errorColor;

    /**
     * 実際に採用されたDB取得元を表示する。
     *
     * @param fromSourceMode LIVEまたはTESTER。
     */
    void updateSourceBadge(const string fromSourceMode) {
        string sourceMode = fromSourceMode;
        StringToUpper(sourceMode);

        if (sourceMode == "LIVE") {
            this.setLabelText("SourceBadge", "LIVE", clrLime);

            return;
        }

        if (sourceMode == "TESTER") {
            this.setLabelText("SourceBadge", "TESTER", this.warningColor);

            return;
        }

        if (sourceMode == "") {
            sourceMode = "-";
        }

        this.setLabelText("SourceBadge", sourceMode, this.mutedColor);
    }

    /**
     * 組み立てた判定内容をラベルに反映する。
     * @return 表示に成功した場合true。
     */
    bool updateDecision(
        const CurrencyStrengthExecutionInfo &fromInfo,
        const bool fromError = false
    ) {
        CurrencyStrengthDecisionDisplay display;
        this.decisionFormatter.build(fromInfo, fromError, display);

        return this.setDecision(display.text, display.textColor, display.tooltip);
    }

    /**
     * 判定ラベルの文字・色・理由を変更時だけ反映する。
     * 失敗時はキャッシュを確定せず、次回に全項目を再試行する。
     *
     * @param fromText 表示する判定文字。
     * @param fromColor 判定色。
     * @param fromTooltip 判定理由。
     * @return 全項目の反映に成功した場合true。
     */
    bool setDecision(const string fromText, const color fromColor, const string fromTooltip) {
        bool initializeProperties = !this.decisionReady;
        this.decisionReady = false;
        string objectName = this.layout.objectPrefix + "Decision";
        if (initializeProperties || this.lastDecisionText != fromText) {
            if (!ObjectSetString(this.layout.chartId, objectName, OBJPROP_TEXT, fromText)) {
                return false;
            }
        }

        if (initializeProperties || this.lastDecisionColor != fromColor) {
            if (!ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_COLOR, fromColor)) {
                return false;
            }
        }

        if (initializeProperties || this.lastDecisionTooltip != fromTooltip) {
            if (!ObjectSetString(this.layout.chartId, objectName, OBJPROP_TOOLTIP, fromTooltip)) {
                return false;
            }
        }

        this.lastDecisionText = fromText;
        this.lastDecisionColor = fromColor;
        this.lastDecisionTooltip = fromTooltip;
        this.decisionReady = true;

        return true;
    }

    /**
     * 期間列内の2通貨を実際の順位位置へ表示する。
     *
     * @param fromBaseLabelName 基軸通貨ラベル名。
     * @param fromQuoteLabelName 決済通貨ラベル名。
     * @param fromColumnCenter 期間列の中心X位置。
     * @param fromBaseCurrency 基軸通貨コード。
     * @param fromBaseRank 基軸通貨順位。
     * @param fromQuoteCurrency 決済通貨コード。
     * @param fromQuoteRank 決済通貨順位。
     */
    void updateRankColumn(
        const string fromBaseLabelName,
        const string fromQuoteLabelName,
        const int fromColumnCenter,
        const string fromBaseCurrency,
        const int fromBaseRank,
        const string fromQuoteCurrency,
        const int fromQuoteRank
    ) {
        bool sameRank = this.layout.isValidRank(fromBaseRank)
            && this.layout.isValidRank(fromQuoteRank)
            && fromBaseRank == fromQuoteRank;

        this.setLabelText(
            fromBaseLabelName,
            this.formatRankEntry(fromBaseCurrency, fromBaseRank, sameRank),
            ConstantCurrency::getColor(fromBaseCurrency)
        );
        this.setLabelText(
            fromQuoteLabelName,
            this.formatRankEntry(fromQuoteCurrency, fromQuoteRank, sameRank),
            ConstantCurrency::getColor(fromQuoteCurrency)
        );

        this.positionRankColumn(
            fromBaseLabelName,
            fromQuoteLabelName,
            fromColumnCenter,
            fromBaseRank,
            fromQuoteRank
        );
    }

    /**
     * 期間列内の2通貨を順位に対応する座標へ配置する。
     *
     * @param fromBaseLabelName 基軸通貨ラベル名。
     * @param fromQuoteLabelName 決済通貨ラベル名。
     * @param fromColumnCenter 期間列の中心X位置。
     * @param fromBaseRank 基軸通貨順位。
     * @param fromQuoteRank 決済通貨順位。
     */
    void positionRankColumn(
        const string fromBaseLabelName,
        const string fromQuoteLabelName,
        const int fromColumnCenter,
        const int fromBaseRank,
        const int fromQuoteRank
    ) {
        bool baseRankValid = this.layout.isValidRank(fromBaseRank);
        bool quoteRankValid = this.layout.isValidRank(fromQuoteRank);
        int baseCenterOffset = fromColumnCenter;
        int quoteCenterOffset = fromColumnCenter;
        int baseTopOffset = this.layout.rankTopOffset;
        int quoteTopOffset = this.layout.rankTopOffset + this.layout.rankRowHeight;

        if (baseRankValid) {
            baseTopOffset = this.layout.getRankTopOffset(fromBaseRank);
        }

        if (quoteRankValid) {
            quoteTopOffset = this.layout.getRankTopOffset(fromQuoteRank);
        }

        if (baseRankValid
                && quoteRankValid
                && fromBaseRank == fromQuoteRank) {
            // 文字サイズと実順位の高さを保ち、中央に接続線の通路を確保する。
            int groupOffset = -8;
            if (fromColumnCenter > this.layout.panelWidth / 2) {
                groupOffset = 8;
            }

            int halfDistance = this.layout.panelWidth / 8 - 3;
            baseCenterOffset = fromColumnCenter + groupOffset - halfDistance;
            quoteCenterOffset = fromColumnCenter + groupOffset + halfDistance;
        }

        this.setLabelPosition(
            fromBaseLabelName,
            baseCenterOffset,
            baseTopOffset
        );
        this.setLabelPosition(
            fromQuoteLabelName,
            quoteCenterOffset,
            quoteTopOffset
        );
    }

    /**
     * 保存済み順位を使用して2期間の順位列を再配置する。
     */
    void repositionRankColumns() {
        if (this.state.lastDisplayAvailable) {
            CurrencyStrengthPairRankInfo pairRankInfo =
                this.state.lastExecutionInfo.pairRankInfo;

            this.updateRankColumn(
                "BaseLongMediumRank",
                "QuoteLongMediumRank",
                this.layout.getColumnCenter(true),
                pairRankInfo.baseCurrency,
                pairRankInfo.baseLongMediumTermAverageRank,
                pairRankInfo.quoteCurrency,
                pairRankInfo.quoteLongMediumTermAverageRank
            );
            this.updateRankColumn(
                "BaseMediumShortRank",
                "QuoteMediumShortRank",
                this.layout.getColumnCenter(false),
                pairRankInfo.baseCurrency,
                pairRankInfo.baseMediumShortTermAverageRank,
                pairRankInfo.quoteCurrency,
                pairRankInfo.quoteMediumShortTermAverageRank
            );

            return;
        }

        this.updateRankColumn(
            "BaseLongMediumRank",
            "QuoteLongMediumRank",
            this.layout.getColumnCenter(true),
            this.state.lastBaseCurrency,
            0,
            this.state.lastQuoteCurrency,
            0
        );
        this.updateRankColumn(
            "BaseMediumShortRank",
            "QuoteMediumShortRank",
            this.layout.getColumnCenter(false),
            this.state.lastBaseCurrency,
            0,
            this.state.lastQuoteCurrency,
            0
        );
    }

    /**
     * 通貨コードと順位をコンパクトな表示文字列へ変換する。
     *
     * @param fromCurrency 通貨コード。
     * @param fromRank 順位。
     * @param fromCompact 同順位の横並び表示では空白を省略する。
     * @return 通貨コードと順位。未取得順位の場合はハイフン。
     */
    string formatRankEntry(
        const string fromCurrency,
        const int fromRank,
        const bool fromCompact = false
    ) {
        string currency = fromCurrency;

        if (currency == "") {
            currency = "-";
        }

        if (!this.layout.isValidRank(fromRank)) {
            return currency + " -";
        }

        string separator = " ";
        if (fromCompact) {
            separator = "";
        }

        return currency + separator + IntegerToString(fromRank) + "位";
    }

    /**
     * M5バー時刻を時計と共通の年月日・時分秒形式へ変換する。
     *
     * @param fromInfo 通貨ペア順位情報。
     * @return サーバー時刻の年月日と時分秒。未取得の場合はハイフン。
     */
    string formatM5BarTime(CurrencyStrengthPairRankInfo &fromInfo) {
        if (fromInfo.m5BarTime <= 0) {
            return "-";
        }

        return TimeUtil::formatYyyymmddhhmiss(fromInfo.m5BarTime);
    }

    /**
     * 固定位置ラベルを生成する。
     *
     * @param fromNameSuffix オブジェクト名の末尾。
     * @param fromLeftOffset パネル左端からの位置。
     * @param fromTopOffset パネル上端からの位置。
     * @param fromFontSize フォントサイズ。
     * @param fromColor 文字色。
     * @param fromText 表示文字列。
     * @param fromAnchor ラベルの配置基準点。
     * @return 生成に成功した場合true。
     */
    bool createLabel(
        string fromNameSuffix,
        int fromLeftOffset,
        int fromTopOffset,
        int fromFontSize,
        color fromColor,
        string fromText,
        ENUM_ANCHOR_POINT fromAnchor = ANCHOR_LEFT_UPPER
    ) {
        string objectName = this.layout.objectPrefix + fromNameSuffix;

        if (!ObjectCreate(this.layout.chartId, objectName, OBJ_LABEL, 0, 0, 0)) {
            return false;
        }

        ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_CORNER, this.layout.corner);
        ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_ANCHOR, fromAnchor);
        this.setLabelPosition(fromNameSuffix, fromLeftOffset, fromTopOffset);
        ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_FONTSIZE, fromFontSize);
        ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_COLOR, fromColor);
        ObjectSetString(this.layout.chartId, objectName, OBJPROP_FONT, this.fontName);
        ObjectSetString(this.layout.chartId, objectName, OBJPROP_TEXT, fromText);
        ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_SELECTABLE, false);
        ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_SELECTED, false);
        ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_HIDDEN, true);
        ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_ZORDER, 2);

        return true;
    }

    /**
     * 文字ラベルをパネル基準位置へ配置する。
     *
     * @param fromNameSuffix オブジェクト名の末尾。
     * @param fromLeftOffset パネル左端からの位置。
     * @param fromTopOffset パネル上端からの位置。
     */
    void setLabelPosition(
        string fromNameSuffix,
        int fromLeftOffset,
        int fromTopOffset
    ) {
        string objectName = this.layout.objectPrefix + fromNameSuffix;
        int labelXDistance = DrawZigZagElliotInfoLayout::getXDistance(
            this.layout.xDistance, fromLeftOffset);

        bool xSucceeded = ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_XDISTANCE, labelXDistance);
        bool ySucceeded = ObjectSetInteger(
            this.layout.chartId,
            objectName,
            OBJPROP_YDISTANCE,
            this.layout.yDistance + fromTopOffset
        );

        if (!xSucceeded || !ySucceeded) {
            this.layout.positionsReady = false;
        }
    }

    /**
     * ラベル文字列と文字色を更新する。
     *
     * @param fromNameSuffix オブジェクト名の末尾。
     * @param fromText 表示文字列。
     * @param fromColor 文字色。
     */
    void setLabelText(
        string fromNameSuffix,
        string fromText,
        color fromColor
    ) {
        string objectName = this.layout.objectPrefix + fromNameSuffix;

        bool textSucceeded = ObjectSetString(this.layout.chartId, objectName, OBJPROP_TEXT, fromText);
        bool colorSucceeded = ObjectSetInteger(this.layout.chartId, objectName, OBJPROP_COLOR, fromColor);

        if (!textSucceeded || !colorSucceeded) {
            this.layout.positionsReady = false;
        }
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_RANK_LABELS_MQH
