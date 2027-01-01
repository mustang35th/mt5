//+------------------------------------------------------------------+
//|                              CurrencyStrengthPairRankBuffers.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_PAIR_RANK_BUFFERS_MQH
#define MSTNG_CURRENCY_STRENGTH_PAIR_RANK_BUFFERS_MQH

#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Constant\ConstantCurrency.mqh>
#include <Mstng\Indicator\CurrencyStrengthRankHistory\CurrencyStrengthPairRankContext.mqh>
#include <Mstng\Indicator\CurrencyStrengthRankHistory\CurrencyStrengthPairRankHistoryProvider.mqh>
#include <Mstng\Strength\CurrencyStrengthCalculationProfile.mqh>

/**
 * 通貨ペアの順位、順位差、方向を8本の表示バッファへ反映する。
 */
class CurrencyStrengthPairRankBuffers {
public:
    /** 基軸通貨の表示順位。 */
    double baseDisplayRankBuffer[];

    /** 決済通貨の表示順位。 */
    double quoteDisplayRankBuffer[];

    /** 基軸通貨の実順位。 */
    double baseActualRankBuffer[];

    /** 決済通貨の実順位。 */
    double quoteActualRankBuffer[];

    /** 方向の表示位置。 */
    double rankSignalDisplayBuffer[];

    /** 方向の色番号。 */
    double rankSignalColorBuffer[];

    /** 順位差を強調する塗り領域の基軸通貨側の境界。 */
    double baseRankFillBuffer[];

    /** 順位差を強調する塗り領域の決済通貨側の境界。 */
    double quoteRankFillBuffer[];

    /**
     * コントローラーが所有するインスタンスを参照する。
     */
    void bind(
        CurrencyStrengthPairRankContext *fromContext,
        CurrencyStrengthPairRankHistoryProvider *fromProvider
    ) {
        this.context = fromContext;
        this.provider = fromProvider;
    }

    /**
     * 2本の表示バッファ、2本の実順位バッファおよび
     * 選択期間の履歴シグナルと順位差の塗りバッファを初期化する。
     *
     * @return 初期化に成功した場合true。
     */
    bool initializeBuffers() {
        // 保存済みチャートの描画設定がある場合もバッファの対応を維持する。
        if (!PlotIndexSetInteger(0, PLOT_DRAW_TYPE, DRAW_LINE)
                || !PlotIndexSetInteger(1, PLOT_DRAW_TYPE, DRAW_LINE)
                || !PlotIndexSetInteger(2, PLOT_DRAW_TYPE, DRAW_NONE)
                || !PlotIndexSetInteger(3, PLOT_DRAW_TYPE, DRAW_NONE)
                || !PlotIndexSetInteger(4, PLOT_DRAW_TYPE, DRAW_COLOR_LINE)
                || !PlotIndexSetInteger(5, PLOT_DRAW_TYPE, DRAW_FILLING)) {
            return false;
        }

        if (!SetIndexBuffer(
            0,
            this.baseDisplayRankBuffer,
            INDICATOR_DATA
        )) {
            return false;
        }

        if (!SetIndexBuffer(
            1,
            this.quoteDisplayRankBuffer,
            INDICATOR_DATA
        )) {
            return false;
        }

        if (!SetIndexBuffer(
            2,
            this.baseActualRankBuffer,
            INDICATOR_DATA
        )) {
            return false;
        }

        if (!SetIndexBuffer(
            3,
            this.quoteActualRankBuffer,
            INDICATOR_DATA
        )) {
            return false;
        }

        if (!SetIndexBuffer(
            4,
            this.rankSignalDisplayBuffer,
            INDICATOR_DATA
        )) {
            return false;
        }

        if (!SetIndexBuffer(
            5,
            this.rankSignalColorBuffer,
            INDICATOR_COLOR_INDEX
        )) {
            return false;
        }

        if (!SetIndexBuffer(
            6,
            this.baseRankFillBuffer,
            INDICATOR_DATA
        )) {
            return false;
        }

        if (!SetIndexBuffer(
            7,
            this.quoteRankFillBuffer,
            INDICATOR_DATA
        )) {
            return false;
        }

        ArraySetAsSeries(this.baseRankFillBuffer, true);
        ArraySetAsSeries(this.quoteRankFillBuffer, true);
        ArraySetAsSeries(this.baseDisplayRankBuffer, true);
        ArraySetAsSeries(this.quoteDisplayRankBuffer, true);
        ArraySetAsSeries(this.baseActualRankBuffer, true);
        ArraySetAsSeries(this.quoteActualRankBuffer, true);
        ArraySetAsSeries(this.rankSignalDisplayBuffer, true);
        ArraySetAsSeries(this.rankSignalColorBuffer, true);

        for (int i = 0; i < 6; i++) {
            PlotIndexSetDouble(i, PLOT_EMPTY_VALUE, EMPTY_VALUE);
        }

        PlotIndexSetInteger(0, PLOT_SHOW_DATA, false);
        PlotIndexSetInteger(1, PLOT_SHOW_DATA, false);
        PlotIndexSetInteger(2, PLOT_SHOW_DATA, true);
        PlotIndexSetInteger(3, PLOT_SHOW_DATA, true);
        PlotIndexSetInteger(4, PLOT_SHOW_DATA, false);
        PlotIndexSetInteger(5, PLOT_SHOW_DATA, false);

        return true;
    }

    /**
     * 表示中通貨ペアに合わせて線の名前と色を設定する。
     */
    void configurePlots() {
        color baseColor = ConstantCurrency::getColor(context.baseCurrency);
        color quoteColor = ConstantCurrency::getColor(context.quoteCurrency);
        string rankPeriodLabel = context.getRankPeriodLabel();

        PlotIndexSetString(
            0,
            PLOT_LABEL,
            context.baseCurrency + " " + rankPeriodLabel + " Position"
        );
        PlotIndexSetString(
            1,
            PLOT_LABEL,
            context.quoteCurrency + " " + rankPeriodLabel + " Position"
        );
        PlotIndexSetString(
            2,
            PLOT_LABEL,
            context.baseCurrency + " " + rankPeriodLabel + " Rank"
        );
        PlotIndexSetString(
            3,
            PLOT_LABEL,
            context.quoteCurrency + " " + rankPeriodLabel + " Rank"
        );
        PlotIndexSetString(
            4,
            PLOT_LABEL,
            rankPeriodLabel + " Signal"
        );

        PlotIndexSetInteger(0, PLOT_LINE_COLOR, baseColor);
        PlotIndexSetInteger(1, PLOT_LINE_COLOR, quoteColor);

        string rankAndName = "";

        if (context.showRibbon) {
            rankAndName = " AND";
        }

        context.indicatorShortName = StringFormat(
            "Currency Strength Rank%s %s/%s %s %s %s -1=Top (%d days)",
            rankAndName,
            context.baseCurrency,
            context.quoteCurrency,
            context.sourceMode,
            CurrencyStrengthCalculationProfile::getVoteWeightModeText(context.weightMode),
            rankPeriodLabel,
            context.displayDays
        );
        // MT5の表示名上限に合わせ、ChartIndicatorNameとの照合を一致させる。
        context.indicatorShortName = StringSubstr(context.indicatorShortName, 0, 63);
        IndicatorSetInteger(INDICATOR_DIGITS, 0);
        IndicatorSetString(INDICATOR_SHORTNAME, context.indicatorShortName);
    }

    /**
     * 全表示バッファを再構築する。
     */
    void fillAllBuffers(
        const int fromRatesTotal,
        const datetime &fromTime[],
        const datetime fromDisplayStartM5BarTime,
        const datetime fromTargetM5BarTime
    ) {
        // DRAW_FILLINGはEMPTY_VALUEの区間を接続するため、非表示区間には0を使用する。
        ArrayInitialize(this.baseRankFillBuffer, 0.0);
        ArrayInitialize(this.quoteRankFillBuffer, 0.0);
        ArrayInitialize(this.baseDisplayRankBuffer, EMPTY_VALUE);
        ArrayInitialize(this.quoteDisplayRankBuffer, EMPTY_VALUE);
        ArrayInitialize(this.baseActualRankBuffer, EMPTY_VALUE);
        ArrayInitialize(this.quoteActualRankBuffer, EMPTY_VALUE);
        ArrayInitialize(this.rankSignalDisplayBuffer, EMPTY_VALUE);
        ArrayInitialize(this.rankSignalColorBuffer, EMPTY_VALUE);

        datetime cachedM5BarTime = 0;
        int cachedBufferIndex = -1;
        int cachedPointIndex = -1;

        for (int i = 0; i < fromRatesTotal; i++) {
            datetime barM5Time = context.floorToM5(fromTime[i]);

            if (barM5Time < fromDisplayStartM5BarTime) {
                break;
            }

            setCachedBufferValues(
                i, barM5Time, fromTargetM5BarTime, cachedM5BarTime, cachedBufferIndex,
                cachedPointIndex
            );
        }
    }

    /**
     * 新規・再計算対象バーの表示値を設定する。
     *
     * @return 先頭から更新した件数。表示期限切れでクリアしたバーを含む。
     */
    int fillNewBars(
        const int fromRatesTotal,
        const int fromPreviousCalculated,
        const datetime &fromTime[],
        const datetime fromDisplayStartM5BarTime,
        const datetime fromTargetM5BarTime
    ) {
        int calculationCount = fromRatesTotal - fromPreviousCalculated + 1;

        if (calculationCount < 1) {
            calculationCount = 1;
        }

        if (calculationCount > fromRatesTotal) {
            calculationCount = fromRatesTotal;
        }

        datetime cachedM5BarTime = 0;
        int cachedBufferIndex = -1;
        int cachedPointIndex = -1;

        for (int i = 0; i < calculationCount; i++) {
            datetime barM5Time = context.floorToM5(fromTime[i]);

            if (barM5Time < fromDisplayStartM5BarTime) {
                clearBufferValues(i);

                continue;
            }

            setCachedBufferValues(
                i, barM5Time, fromTargetM5BarTime, cachedM5BarTime, cachedBufferIndex,
                cachedPointIndex
            );
        }

        return calculationCount;
    }

    /**
     * DB再取得で変更された範囲のうち、先頭の更新済みバーを除いて表示値を更新する。
     *
     * @param fromStartBufferIndex 更新開始位置。新規足の更新済み件数を指定する。
     */
    void fillChangedBuffers(
        const int fromRatesTotal,
        const datetime &fromTime[],
        const datetime fromChangedStartM5BarTime,
        const datetime fromDisplayStartM5BarTime,
        const datetime fromTargetM5BarTime,
        const int fromStartBufferIndex = 0
    ) {
        datetime cachedM5BarTime = 0;
        int cachedBufferIndex = -1;
        int cachedPointIndex = -1;

        for (int i = fromStartBufferIndex; i < fromRatesTotal; i++) {
            datetime barM5Time = context.floorToM5(fromTime[i]);

            if (barM5Time < fromChangedStartM5BarTime
                    || barM5Time < fromDisplayStartM5BarTime) {
                break;
            }

            setCachedBufferValues(
                i, barM5Time, fromTargetM5BarTime, cachedM5BarTime, cachedBufferIndex,
                cachedPointIndex
            );
        }
    }

    /**
     * 表示期間から外れたバーを空値へ戻す。
     */
    void clearExpiredBuffers(
        const int fromRatesTotal,
        const datetime &fromTime[],
        const datetime fromPreviousStartM5BarTime,
        const datetime fromDisplayStartM5BarTime
    ) {
        if (fromPreviousStartM5BarTime <= 0
                || fromDisplayStartM5BarTime <= fromPreviousStartM5BarTime) {
            return;
        }

        int boundaryIndex = iBarShift(
            _Symbol,
            _Period,
            fromDisplayStartM5BarTime,
            false
        );

        if (boundaryIndex < 0) {
            return;
        }

        for (int i = boundaryIndex; i < fromRatesTotal; i++) {
            datetime barM5Time = context.floorToM5(fromTime[i]);

            if (barM5Time < fromPreviousStartM5BarTime) {
                break;
            }

            if (barM5Time < fromDisplayStartM5BarTime) {
                clearBufferValues(i);
            }
        }
    }

private:
    /** 順位履歴。 */
    CurrencyStrengthPairRankHistoryProvider *provider;

    /** 設定と共有状態。 */
    CurrencyStrengthPairRankContext *context;

    /**
     * 同じ更新処理内で同じM5時刻が続く場合は、計算済みの表示値を再利用する。
     * 欠損・無効順位の空値と塗りの0も再利用し、次の更新処理へは持ち越さない。
     *
     * @param fromBufferIndex 設定先のバッファ位置。
     * @param fromBarM5Time 対象バーのM5時刻。
     * @param fromTargetM5BarTime 使用可能なM5時刻の上限。
     * @param fromCachedM5BarTime この更新処理で最後に計算したM5時刻。
     * @param fromCachedBufferIndex 計算済みのバッファ位置。更新処理の開始時は-1。
     * @param fromCachedPointIndex 前回検索した履歴位置。更新処理の開始時は-1。
     */
    void setCachedBufferValues(
        const int fromBufferIndex,
        const datetime fromBarM5Time,
        const datetime fromTargetM5BarTime,
        datetime &fromCachedM5BarTime,
        int &fromCachedBufferIndex,
        int &fromCachedPointIndex
    ) {
        if (fromCachedBufferIndex < 0 || fromCachedM5BarTime != fromBarM5Time) {
            setBufferValues(
                fromBufferIndex, fromBarM5Time, fromTargetM5BarTime, fromCachedPointIndex
            );
            fromCachedM5BarTime = fromBarM5Time;
            fromCachedBufferIndex = fromBufferIndex;

            return;
        }

        this.baseDisplayRankBuffer[fromBufferIndex] = this.baseDisplayRankBuffer[fromCachedBufferIndex];
        this.quoteDisplayRankBuffer[fromBufferIndex] = this.quoteDisplayRankBuffer[fromCachedBufferIndex];
        this.baseActualRankBuffer[fromBufferIndex] = this.baseActualRankBuffer[fromCachedBufferIndex];
        this.quoteActualRankBuffer[fromBufferIndex] = this.quoteActualRankBuffer[fromCachedBufferIndex];
        this.rankSignalDisplayBuffer[fromBufferIndex] = this.rankSignalDisplayBuffer[fromCachedBufferIndex];
        this.rankSignalColorBuffer[fromBufferIndex] = this.rankSignalColorBuffer[fromCachedBufferIndex];
        this.baseRankFillBuffer[fromBufferIndex] = this.baseRankFillBuffer[fromCachedBufferIndex];
        this.quoteRankFillBuffer[fromBufferIndex] = this.quoteRankFillBuffer[fromCachedBufferIndex];
    }

    /**
     * 指定バーへ対応するM5順位を設定する。
     *
     * @param fromCachedPointIndex 前回検索した履歴位置。検索結果で更新し、欠損時は-1。
     */
    void setBufferValues(
        const int fromBufferIndex,
        const datetime fromBarM5Time,
        const datetime fromTargetM5BarTime,
        int &fromCachedPointIndex
    ) {
        if (fromBarM5Time <= 0 || fromBarM5Time > fromTargetM5BarTime) {
            fromCachedPointIndex = -1;
            clearBufferValues(fromBufferIndex);

            return;
        }

        int pointIndex = provider.findRankPointIndex(fromBarM5Time, fromCachedPointIndex);
        fromCachedPointIndex = pointIndex;

        if (pointIndex < 0) {
            clearBufferValues(fromBufferIndex);

            return;
        }

        int baseRank = provider.rankPoints[pointIndex].baseLongMediumTermAverageRank;
        int quoteRank = provider.rankPoints[pointIndex].quoteLongMediumTermAverageRank;

        if (context.periodMode == CURRENCY_STRENGTH_RANK_PERIOD_MEDIUM_SHORT) {
            baseRank = provider.rankPoints[pointIndex].baseMediumShortTermAverageRank;
            quoteRank = provider.rankPoints[pointIndex].quoteMediumShortTermAverageRank;
        }

        if (baseRank < 1
                || baseRank > 8
                || quoteRank < 1
                || quoteRank > 8) {
            clearBufferValues(fromBufferIndex);

            return;
        }

        bool isHighlighted = context.isRankSignalHighlighted(baseRank, quoteRank);

        this.baseDisplayRankBuffer[fromBufferIndex] = getDisplayRankValue(baseRank);
        this.quoteDisplayRankBuffer[fromBufferIndex] = getDisplayRankValue(quoteRank);
        this.baseActualRankBuffer[fromBufferIndex] = getActualRankValue(baseRank);
        this.quoteActualRankBuffer[fromBufferIndex] = getActualRankValue(quoteRank);
        this.rankSignalDisplayBuffer[fromBufferIndex] = rankSignalDisplayPosition;
        this.rankSignalColorBuffer[fromBufferIndex] = (double)getRankSignalColorIndex(
            baseRank,
            quoteRank,
            isHighlighted
        );

        this.baseRankFillBuffer[fromBufferIndex] = 0.0;
        this.quoteRankFillBuffer[fromBufferIndex] = 0.0;

        if (isHighlighted) {
            this.baseRankFillBuffer[fromBufferIndex] = this.baseDisplayRankBuffer[fromBufferIndex];
            this.quoteRankFillBuffer[fromBufferIndex] = this.quoteDisplayRankBuffer[fromBufferIndex];
        }
    }

    /**
     * 指定バーの表示値と実順位を空値へ戻す。
     */
    void clearBufferValues(const int fromBufferIndex) {
        this.baseRankFillBuffer[fromBufferIndex] = 0.0;
        this.quoteRankFillBuffer[fromBufferIndex] = 0.0;
        this.baseDisplayRankBuffer[fromBufferIndex] = EMPTY_VALUE;
        this.quoteDisplayRankBuffer[fromBufferIndex] = EMPTY_VALUE;
        this.baseActualRankBuffer[fromBufferIndex] = EMPTY_VALUE;
        this.quoteActualRankBuffer[fromBufferIndex] = EMPTY_VALUE;
        this.rankSignalDisplayBuffer[fromBufferIndex] = EMPTY_VALUE;
        this.rankSignalColorBuffer[fromBufferIndex] = EMPTY_VALUE;
    }

    /**
     * 売買方向と計算済みの強調判定結果から方向バーの色番号を取得する。
     *
     * @param fromBaseRank 基軸通貨の順位。
     * @param fromQuoteRank 決済通貨の順位。
     * @param fromIsHighlighted 塗りと共用する強調判定結果。
     * @return 強調BUYは0、強調SELLは1、同順位は2、通常BUYは3、通常SELLは4。
     */
    int getRankSignalColorIndex(
        const int fromBaseRank,
        const int fromQuoteRank,
        const bool fromIsHighlighted
    ) {
        CurrencyStrengthRankSignal rankSignal = context.getRankSignal(
            fromBaseRank,
            fromQuoteRank
        );
        if (!fromIsHighlighted) {
            if (rankSignal == CURRENCY_STRENGTH_RANK_SIGNAL_BUY) {
                return 3;
            }

            if (rankSignal == CURRENCY_STRENGTH_RANK_SIGNAL_SELL) {
                return 4;
            }
        }

        return (int)rankSignal;
    }

    /**
     * DB順位を1位が上になる表示位置へ変換する。
     *
     * @param fromRank DB順位。
     * @return 1位を-1、8位を-8とした表示位置。それ以外は空値。
     */
    double getDisplayRankValue(const int fromRank) {
        if (fromRank < 1 || fromRank > 8) {
            return EMPTY_VALUE;
        }

        return (double)(0 - fromRank);
    }

    /**
     * DB順位をデータウィンドウ用の実順位へ変換する。
     *
     * @param fromRank DB順位。
     * @return 1～8の場合は実順位、それ以外は空値。
     */
    double getActualRankValue(const int fromRank) {
        if (fromRank < 1 || fromRank > 8) {
            return EMPTY_VALUE;
        }

        return (double)fromRank;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_PAIR_RANK_BUFFERS_MQH
