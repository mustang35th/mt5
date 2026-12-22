//+------------------------------------------------------------------+
//|                            CurrencyStrengthDecisionFormatter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_DECISION_FORMATTER_MQH
#define MSTNG_CURRENCY_STRENGTH_DECISION_FORMATTER_MQH

#include <Mstng\Strength\CurrencyStrengthExecutionInfo.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthPairRankInfo.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthRankAndSignal.mqh>

/**
 * 通貨強弱の判定ラベルに同時に反映する内容。
 */
struct CurrencyStrengthDecisionDisplay {
    /** 方向と順位条件の成立状況。 */
    string text;

    /** 表示状態に対応する文字色。 */
    color textColor;

    /** 期間別の説明。 */
    string tooltip;
};

/**
 * 通貨ペアの順位情報から表示内容を作る。チャート操作やエントリー判定は行わない。
 */
class CurrencyStrengthDecisionFormatter {
public:
    /**
     * 描画側と共通の時間足と配色を初期化する。
     */
    void configure(const ENUM_TIMEFRAMES fromChartPeriod, const color fromMutedColor, const color fromWarningColor) {
        this.decisionChartPeriod = fromChartPeriod;
        this.mutedColor = fromMutedColor;
        this.warningColor = fromWarningColor;
        this.buyColor = clrDeepSkyBlue;
        this.sellColor = clrHotPink;
    }

    /**
     * 中短期を参考表示にするM15のときtrue。
     */
    bool isM15() {
        return this.decisionChartPeriod == PERIOD_M15;
    }

    /**
     * 長中期と中短期の方向一致、READY／WATCHと各期間の理由を表示する。
     * 両期間に順位差基準4または方向に合う1位・8位を使い、古い順位・取得エラーでは方向だけを表示する。
     * M15は長中期の固定順位差2または方向に合う1位・8位を判定し、中短期は参考表示とする。
     *
     * @param fromInfo 取得済みの実行時通貨強弱情報。
     * @param fromError 取得エラーにより前回の順位を表示する場合true。
     * @param fromDisplay 判定ラベルの出力先。
     */
    void build(
        const CurrencyStrengthExecutionInfo &fromInfo,
        const bool fromError,
        CurrencyStrengthDecisionDisplay &fromDisplay
    ) {
        if (this.isM15()) {
            this.buildM15(fromInfo, fromError, fromDisplay);

            return;
        }

        int longMediumDifference = fromInfo.getLongMediumRankDifference();
        int mediumShortDifference = fromInfo.getMediumShortRankDifference();
        string decisionText = "MIXED";
        color decisionColor = this.warningColor;
        bool directionAligned = false;
        if (longMediumDifference > 0 && mediumShortDifference > 0) {
            decisionText = "BUY一致";
            decisionColor = this.buyColor;
            directionAligned = true;
        } else if (longMediumDifference < 0 && mediumShortDifference < 0) {
            decisionText = "SELL一致";
            decisionColor = this.sellColor;
            directionAligned = true;
        }

        if (fromError) {
            fromDisplay.text = decisionText;
            fromDisplay.textColor = this.mutedColor;
            fromDisplay.tooltip = "ERROR：前回の順位を表示しています。READY／WATCHは判定しません。";

            return;
        }

        string tooltip = "通貨強弱のみの判定（順位差基準4）。";
        bool currentRanks = fromInfo.targetM5BarTime > 0 && fromInfo.isExactM5Bar();
        if (this.decisionChartPeriod == PERIOD_M1 && directionAligned
                && fromInfo.isM1LongMediumPullbackApplied(longMediumDifference > 0)
                && fromInfo.mediumShortGapDirection.targetM5BarTime == fromInfo.targetM5BarTime
                && fromInfo.mediumShortGapDirection.enabled && fromInfo.mediumShortGapDirection.isMatched(longMediumDifference > 0)) {
            tooltip += "\nM1の通貨強弱条件：" + fromInfo.longMediumGapDirection.getM1LongMediumPullbackText();
        }

        if (!currentRanks) {
            tooltip += "\n対象M5時刻と一致する順位を未取得のため、READY／WATCHは判定しません。"
                + "\n以下は表示中の順位による参考情報です。";
            decisionColor = this.mutedColor;
        } else if (directionAligned) {
            int longMediumDirection = CurrencyStrengthRankAndSignal::getLongMediumDirection(
                fromInfo.pairRankInfo.baseLongMediumTermAverageRank,
                fromInfo.pairRankInfo.quoteLongMediumTermAverageRank,
                4
            );
            int mediumShortDirection = CurrencyStrengthRankAndSignal::getMediumShortDirection(
                fromInfo.pairRankInfo.baseMediumShortTermAverageRank,
                fromInfo.pairRankInfo.quoteMediumShortTermAverageRank,
                4
            );
            if (longMediumDirection != 0 && mediumShortDirection != 0) {
                decisionText += "｜READY";
                tooltip += "\nREADY：両期間の方向と順位条件が成立。";
            } else {
                decisionText += "｜WATCH";
                decisionColor = this.warningColor;
                tooltip += "\nWATCH：両期間の方向は一致、順位条件は未達。";
            }
        } else if (longMediumDifference == 0 || mediumShortDifference == 0) {
            tooltip += "\nMIXED：同順位の期間があり、両期間の方向は一致していません。";
        } else {
            tooltip += "\nMIXED：長中期と中短期の方向が逆です。";
        }

        tooltip += "\n" + this.getPeriodDecisionTooltip(fromInfo.pairRankInfo, true)
            + "\n" + this.getPeriodDecisionTooltip(fromInfo.pairRankInfo, false);
        if (fromInfo.longMediumGapDirectionFilterEnabled) {
            tooltip += "\n\n" + fromInfo.longMediumGapDirection.getTooltip();
        }

        if (fromInfo.mediumShortGapDirectionFilterEnabled) {
            tooltip += "\n\n" + fromInfo.mediumShortGapDirection.getTooltip(false);
        }

        if (fromInfo.longMediumGapDirectionFilterEnabled || fromInfo.mediumShortGapDirectionFilterEnabled) {
            tooltip += "\n増減フィルタはエントリーの追加条件です。READY／WATCHには含めません。";
        }

        fromDisplay.text = decisionText;
        fromDisplay.textColor = decisionColor;
        fromDisplay.tooltip = tooltip;
    }

    /**
     * 順位差を売買方向表示へ変換する。
     *
     * @param fromDifference 決済通貨順位から基軸通貨順位を引いた値。
     * @return BUY、SELLまたはFLATと順位差。
     */
    string formatSignal(const int fromDifference) {
        if (fromDifference > 0) {
            return StringFormat("BUY +%d", fromDifference);
        }

        if (fromDifference < 0) {
            return StringFormat("SELL %d", fromDifference);
        }

        return "FLAT 0";
    }

    /**
     * 順位差に対応する文字色を取得する。
     *
     * @param fromDifference 順位差。
     * @return 売買方向に対応する文字色。
     */
    color getSignalColor(const int fromDifference) {
        if (fromDifference > 0) {
            return this.buyColor;
        }

        if (fromDifference < 0) {
            return this.sellColor;
        }

        return this.mutedColor;
    }

private:
    /** READY／WATCHの表示に使用する時間足。 */
    ENUM_TIMEFRAMES decisionChartPeriod;

    /** 補助文字色。 */
    color mutedColor;

    /** 警告文字色。 */
    color warningColor;

    /** 買い方向文字色。 */
    color buyColor;

    /** 売り方向文字色。 */
    color sellColor;

    /**
     * M15の長中期順位差2または方向に合う1位・8位でREADY／WATCHを表示する。
     * 取得エラー・対象M5時刻との不一致では従来どおり判定を保留する。
     *
     * @param fromInfo 取得済みの実行時通貨強弱情報。
     * @param fromError 取得エラーにより前回順位を表示する場合true。
     * @param fromDisplay 判定ラベルの出力先。
     */
    void buildM15(
        const CurrencyStrengthExecutionInfo &fromInfo,
        const bool fromError,
        CurrencyStrengthDecisionDisplay &fromDisplay
    ) {
        int difference = fromInfo.getLongMediumRankDifference();
        string decisionText = "長中期 同順位";
        color decisionColor = this.warningColor;
        if (difference > 0) {
            decisionText = "長中期 BUY";
            decisionColor = this.buyColor;
        } else if (difference < 0) {
            decisionText = "長中期 SELL";
            decisionColor = this.sellColor;
        }

        if (fromError) {
            fromDisplay.text = decisionText;
            fromDisplay.textColor = this.mutedColor;
            fromDisplay.tooltip = "ERROR：前回の順位を表示しています。READY／WATCHは判定しません。"
                    + "\nM15は長中期の差2以上、または買う通貨1位・売る通貨8位を判定し、中短期は参考です。";

            return;
        }

        string tooltip = "M15通貨強弱のみの判定：長中期の順位差2以上、"
            + "または買う通貨が1位、または売る通貨が8位。"
            + "同順位は対象外。中短期は参考（判定外）。";
        bool currentRanks = fromInfo.targetM5BarTime > 0 && fromInfo.isExactM5Bar();
        if (!currentRanks) {
            tooltip += "\n対象M5時刻と一致する順位を未取得のため、READY／WATCHは判定しません。"
                + "\n以下は表示中の順位による参考情報です。";
            decisionColor = this.mutedColor;
        } else if (CurrencyStrengthRankAndSignal::getM15LongMediumDirection(
                fromInfo.pairRankInfo.baseLongMediumTermAverageRank,
                fromInfo.pairRankInfo.quoteLongMediumTermAverageRank) != 0) {
            decisionText += "｜READY";
            tooltip += "\nREADY：長中期の順位条件が成立。";
        } else {
            decisionText += "｜WATCH";
            decisionColor = this.warningColor;
            tooltip += "\nWATCH：長中期が同順位、または差2未満で買う通貨1位・売る通貨8位にも該当しません。";
        }

        tooltip += "\n" + this.getPeriodDecisionTooltip(fromInfo.pairRankInfo, true)
            + "\n" + this.getPeriodDecisionTooltip(fromInfo.pairRankInfo, false);
        if (fromInfo.longMediumGapDirectionFilterEnabled) {
            tooltip += "\n\n" + fromInfo.longMediumGapDirection.getTooltip()
                + "\n増減フィルタはエントリーの追加条件です。READY／WATCHには含めません。";
        }

        fromDisplay.text = decisionText;
        fromDisplay.textColor = decisionColor;
        fromDisplay.tooltip = tooltip;
    }

    /**
     * 指定期間の順位・方向と、成立または未達の理由を取得する。
     *
     * @param fromInfo 表示する通貨ペア順位。
     * @param fromLongMedium 長中期を説明する場合true。falseは中短期。
     * @return 期間名、順位差、条件達成状況の説明。
     */
    string getPeriodDecisionTooltip(
        const CurrencyStrengthPairRankInfo &fromInfo,
        const bool fromLongMedium
    ) {
        string periodLabel = "長中期";
        int baseRank = fromInfo.baseLongMediumTermAverageRank;
        int quoteRank = fromInfo.quoteLongMediumTermAverageRank;
        if (!fromLongMedium) {
            periodLabel = "中短期";
            baseRank = fromInfo.baseMediumShortTermAverageRank;
            quoteRank = fromInfo.quoteMediumShortTermAverageRank;
        }

        int difference = quoteRank - baseRank;
        string tooltip = periodLabel + "：" + this.formatSignal(difference)
            + StringFormat("（%s %d位／%s %d位）",
                fromInfo.baseCurrency, baseRank, fromInfo.quoteCurrency, quoteRank);
        int minimumDifference = 4;
        if (this.isM15()) {
            if (!fromLongMedium) {
                return tooltip + "\n参考：M15のREADY／WATCH判定には使用しません。";
            }

            minimumDifference = 2;
        }

        if (difference == 0) {
            return tooltip + "\n未達：同順位です。";
        }

        if (MathAbs(difference) >= minimumDifference) {
            return tooltip + "\n成立：順位差" + (string)minimumDifference + "以上。";
        }

        int periodDirection = 0;
        if (fromLongMedium) {
            periodDirection = CurrencyStrengthRankAndSignal::getLongMediumDirection(
                baseRank, quoteRank, minimumDifference);
        } else {
            periodDirection = CurrencyStrengthRankAndSignal::getMediumShortDirection(
                baseRank, quoteRank, minimumDifference);
        }

        if (periodDirection != 0) {
            string strongCurrency = fromInfo.baseCurrency;
            string weakCurrency = fromInfo.quoteCurrency;
            int strongRank = baseRank;
            if (difference < 0) {
                strongCurrency = fromInfo.quoteCurrency;
                weakCurrency = fromInfo.baseCurrency;
                strongRank = quoteRank;
            }

            if (strongRank == 1) {
                return tooltip + "\n成立：買う通貨" + strongCurrency + "が1位。";
            }

            return tooltip + "\n成立：売る通貨" + weakCurrency + "が8位。";
        }

        return tooltip + "\n未達：差" + (string)minimumDifference
            + "未満で、強い通貨1位・弱い通貨8位にも該当しません。";
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_DECISION_FORMATTER_MQH
