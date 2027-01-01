//+------------------------------------------------------------------+
//|                               CurrencyStrengthAllRankBuffers.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_ALL_RANK_BUFFERS_MQH
#define MSTNG_CURRENCY_STRENGTH_ALL_RANK_BUFFERS_MQH

#include <Mstng\Strength\CurrencyStrengthPairInfo.mqh>
#include <Mstng\Strength\Rank\CurrencyStrengthAllRankHistoryProvider.mqh>

/**
 * 8通貨の描画位置とデータウィンドウ用実順位を同期して更新する。
 */
class CurrencyStrengthAllRankBuffers {
public:
    /**
     * 履歴と描画設定を紐付け、表示・実順位の順で16本を登録する。
     */
    bool initialize(CurrencyStrengthAllRankContext *fromContext, CurrencyStrengthAllRankHistoryProvider *fromProvider,
            const bool fromHighlight) {
        context = fromContext;
        provider = fromProvider;
        if (!initializeBuffers()) {
            return false;
        }

        configurePlots(fromHighlight);

        return true;
    }

    /**
     * 端末が確保したバー数を返す。
     */
    int size() { return ArraySize(usdDisplayRankBuffer); }

    /**
     * 全表示バッファを構築する。
     *
     * @param fromRatesTotal チャートバー総数。
     * @param fromTime チャートバー時刻配列。
     * @param fromDisplayStartM5BarTime 表示開始M5時刻。
     * @param fromTargetM5BarTime 表示終端M5時刻。
     */
    void fillAllBuffers(
        const int fromRatesTotal,
        const datetime &fromTime[],
        const datetime fromDisplayStartM5BarTime,
        const datetime fromTargetM5BarTime
    ) {
        initializeAllBufferValues();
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
     * 新規または再計算対象バーの表示値を設定する。
     *
     * @param fromRatesTotal チャートバー総数。
     * @param fromPreviousCalculated 前回計算済みバー数。
     * @param fromTime チャートバー時刻配列。
     * @param fromDisplayStartM5BarTime 表示開始M5時刻。
     * @param fromTargetM5BarTime 表示終端M5時刻。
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
     * @param fromRatesTotal チャートバー総数。
     * @param fromTime チャートバー時刻配列。
     * @param fromChangedStartM5BarTime 変更範囲開始M5時刻。
     * @param fromDisplayStartM5BarTime 表示開始M5時刻。
     * @param fromTargetM5BarTime 表示終端M5時刻。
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
     *
     * @param fromRatesTotal チャートバー総数。
     * @param fromTime チャートバー時刻配列。
     * @param fromPreviousStartM5BarTime 前回表示開始M5時刻。
     * @param fromDisplayStartM5BarTime 現在表示開始M5時刻。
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

    /**
     * 全通貨実順位が揃う最新バッファ番号を取得する。
     * 表示開始時刻より古い足に達したら探索を終了し、履歴がない場合は探索を省く。
     *
     * @param fromRatesTotal チャートバー総数。
     * @param fromTime 新しい足から古い足へ並ぶチャートバー時刻配列。
     * @param fromDisplayStartM5BarTime M5境界に揃えた表示開始時刻。
     * @return 最新有効バッファ番号。存在しない場合は-1。
     */
    int findLatestRankBufferIndex(
        const int fromRatesTotal,
        const datetime &fromTime[],
        const datetime fromDisplayStartM5BarTime
    ) {
        if (provider.getRankPointCount() <= 0) {
            return -1;
        }

        for (int i = 0; i < fromRatesTotal; i++) {
            if (fromTime[i] < fromDisplayStartM5BarTime) {
                break;
            }

            bool allRanksValid = true;

            for (int j = 0; j < 8; j++) {
                if (!isActualRankBufferValue(
                    getActualRankBufferValue(j, i)
                )) {
                    allRanksValid = false;

                    break;
                }
            }

            if (allRanksValid) {
                return i;
            }
        }

        return -1;
    }

    /**
     * 指定通貨の実順位バッファ値を取得する。
     *
     * @param fromCurrencyIndex 通貨番号。
     * @param fromBufferIndex バッファ番号。
     * @return 実順位。範囲外の場合は空値。
     */
    double getActualRankBufferValue(
        const int fromCurrencyIndex,
        const int fromBufferIndex
    ) {
        switch (fromCurrencyIndex) {
            case 0:
                return usdActualRankBuffer[fromBufferIndex];
            case 1:
                return jpyActualRankBuffer[fromBufferIndex];
            case 2:
                return eurActualRankBuffer[fromBufferIndex];
            case 3:
                return gbpActualRankBuffer[fromBufferIndex];
            case 4:
                return audActualRankBuffer[fromBufferIndex];
            case 5:
                return nzdActualRankBuffer[fromBufferIndex];
            case 6:
                return cadActualRankBuffer[fromBufferIndex];
            case 7:
                return chfActualRankBuffer[fromBufferIndex];
        }

        return EMPTY_VALUE;
    }

private:
    /** インスタンス共通の設定と計測先。 */
    CurrencyStrengthAllRankContext *context;

    /** 参照する順位履歴。 */
    CurrencyStrengthAllRankHistoryProvider *provider;

    /** USDの描画位置バッファ。 */
    double usdDisplayRankBuffer[];

    /** JPYの描画位置バッファ。 */
    double jpyDisplayRankBuffer[];

    /** EURの描画位置バッファ。 */
    double eurDisplayRankBuffer[];

    /** GBPの描画位置バッファ。 */
    double gbpDisplayRankBuffer[];

    /** AUDの描画位置バッファ。 */
    double audDisplayRankBuffer[];

    /** NZDの描画位置バッファ。 */
    double nzdDisplayRankBuffer[];

    /** CADの描画位置バッファ。 */
    double cadDisplayRankBuffer[];

    /** CHFの描画位置バッファ。 */
    double chfDisplayRankBuffer[];

    /** USDの実順位バッファ。 */
    double usdActualRankBuffer[];

    /** JPYの実順位バッファ。 */
    double jpyActualRankBuffer[];

    /** EURの実順位バッファ。 */
    double eurActualRankBuffer[];

    /** GBPの実順位バッファ。 */
    double gbpActualRankBuffer[];

    /** AUDの実順位バッファ。 */
    double audActualRankBuffer[];

    /** NZDの実順位バッファ。 */
    double nzdActualRankBuffer[];

    /** CADの実順位バッファ。 */
    double cadActualRankBuffer[];

    /** CHFの実順位バッファ。 */
    double chfActualRankBuffer[];

    /**
     * 8本の表示バッファと8本の実順位バッファを初期化する。
     *
     * @return 初期化に成功した場合true。
     */
    bool initializeBuffers() {
        if (!initializeBuffer(0, usdDisplayRankBuffer)
                || !initializeBuffer(1, jpyDisplayRankBuffer)
                || !initializeBuffer(2, eurDisplayRankBuffer)
                || !initializeBuffer(3, gbpDisplayRankBuffer)
                || !initializeBuffer(4, audDisplayRankBuffer)
                || !initializeBuffer(5, nzdDisplayRankBuffer)
                || !initializeBuffer(6, cadDisplayRankBuffer)
                || !initializeBuffer(7, chfDisplayRankBuffer)
                || !initializeBuffer(8, usdActualRankBuffer)
                || !initializeBuffer(9, jpyActualRankBuffer)
                || !initializeBuffer(10, eurActualRankBuffer)
                || !initializeBuffer(11, gbpActualRankBuffer)
                || !initializeBuffer(12, audActualRankBuffer)
                || !initializeBuffer(13, nzdActualRankBuffer)
                || !initializeBuffer(14, cadActualRankBuffer)
                || !initializeBuffer(15, chfActualRankBuffer)) {
            return false;
        }

        for (int i = 0; i < 16; i++) {
            PlotIndexSetDouble(i, PLOT_EMPTY_VALUE, EMPTY_VALUE);
            PlotIndexSetInteger(i, PLOT_SHOW_DATA, i >= 8);
        }

        return true;
    }

    /**
     * 指定した1次元バッファをインジケーターバッファへ登録する。
     *
     * @param fromIndex バッファ番号。
     * @param fromBuffer 登録する動的配列。
     * @return 登録に成功した場合true。
     */
    bool initializeBuffer(const int fromIndex, double &fromBuffer[]) {
        if (!SetIndexBuffer(fromIndex, fromBuffer, INDICATOR_DATA)) {
            return false;
        }

        ArraySetAsSeries(fromBuffer, true);

        return true;
    }

    /**
     * 全通貨の線名、色、太さを設定する。
     */
    void configurePlots(const bool fromHighlight) {
        CurrencyStrengthPairInfo pair;
        pair.load(_Symbol);
        string baseCurrency = pair.baseCurrency;
        string quoteCurrency = pair.quoteCurrency;
        StringToUpper(baseCurrency);
        StringToUpper(quoteCurrency);
        string rankPeriodLabel = context.getRankPeriodLabel();

        for (int i = 0; i < 8; i++) {
            string currencyName = context.getCurrencyName(i);
            int lineWidth = 1;

            if (fromHighlight
                    && (currencyName == baseCurrency
                        || currencyName == quoteCurrency)) {
                lineWidth = 3;
            }

            PlotIndexSetString(
                i,
                PLOT_LABEL,
                currencyName + " " + rankPeriodLabel + " Position"
            );
            PlotIndexSetInteger(
                i,
                PLOT_LINE_COLOR,
                ConstantCurrency::getColor(currencyName)
            );
            PlotIndexSetInteger(i, PLOT_LINE_WIDTH, lineWidth);
            PlotIndexSetString(
                8 + i,
                PLOT_LABEL,
                currencyName + " " + rankPeriodLabel + " Rank"
            );
        }

        IndicatorSetInteger(INDICATOR_DIGITS, 0);
        IndicatorSetString(
            INDICATOR_SHORTNAME,
            StringFormat(
                "Currency Strength All Rank %s %s %s -1=Top (%d days)",
                provider.sourceTitle(),
                CurrencyStrengthCalculationProfile::getVoteWeightModeText(
                    context.weightMode
                ),
                rankPeriodLabel,
                context.displayDays
            )
        );
    }

    /**
     * 全通貨バッファを空値で初期化する。
     */
    void initializeAllBufferValues() {
        ArrayInitialize(usdDisplayRankBuffer, EMPTY_VALUE);
        ArrayInitialize(jpyDisplayRankBuffer, EMPTY_VALUE);
        ArrayInitialize(eurDisplayRankBuffer, EMPTY_VALUE);
        ArrayInitialize(gbpDisplayRankBuffer, EMPTY_VALUE);
        ArrayInitialize(audDisplayRankBuffer, EMPTY_VALUE);
        ArrayInitialize(nzdDisplayRankBuffer, EMPTY_VALUE);
        ArrayInitialize(cadDisplayRankBuffer, EMPTY_VALUE);
        ArrayInitialize(chfDisplayRankBuffer, EMPTY_VALUE);
        ArrayInitialize(usdActualRankBuffer, EMPTY_VALUE);
        ArrayInitialize(jpyActualRankBuffer, EMPTY_VALUE);
        ArrayInitialize(eurActualRankBuffer, EMPTY_VALUE);
        ArrayInitialize(gbpActualRankBuffer, EMPTY_VALUE);
        ArrayInitialize(audActualRankBuffer, EMPTY_VALUE);
        ArrayInitialize(nzdActualRankBuffer, EMPTY_VALUE);
        ArrayInitialize(cadActualRankBuffer, EMPTY_VALUE);
        ArrayInitialize(chfActualRankBuffer, EMPTY_VALUE);
    }

    /**
     * 同じ更新処理内で同じM5時刻が続く場合は、計算済みの全16バッファを再利用する。
     * 欠損・無効順位・未来時刻の空値も再利用し、次の更新処理へは持ち越さない。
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

        usdDisplayRankBuffer[fromBufferIndex] = usdDisplayRankBuffer[fromCachedBufferIndex];
        jpyDisplayRankBuffer[fromBufferIndex] = jpyDisplayRankBuffer[fromCachedBufferIndex];
        eurDisplayRankBuffer[fromBufferIndex] = eurDisplayRankBuffer[fromCachedBufferIndex];
        gbpDisplayRankBuffer[fromBufferIndex] = gbpDisplayRankBuffer[fromCachedBufferIndex];
        audDisplayRankBuffer[fromBufferIndex] = audDisplayRankBuffer[fromCachedBufferIndex];
        nzdDisplayRankBuffer[fromBufferIndex] = nzdDisplayRankBuffer[fromCachedBufferIndex];
        cadDisplayRankBuffer[fromBufferIndex] = cadDisplayRankBuffer[fromCachedBufferIndex];
        chfDisplayRankBuffer[fromBufferIndex] = chfDisplayRankBuffer[fromCachedBufferIndex];
        usdActualRankBuffer[fromBufferIndex] = usdActualRankBuffer[fromCachedBufferIndex];
        jpyActualRankBuffer[fromBufferIndex] = jpyActualRankBuffer[fromCachedBufferIndex];
        eurActualRankBuffer[fromBufferIndex] = eurActualRankBuffer[fromCachedBufferIndex];
        gbpActualRankBuffer[fromBufferIndex] = gbpActualRankBuffer[fromCachedBufferIndex];
        audActualRankBuffer[fromBufferIndex] = audActualRankBuffer[fromCachedBufferIndex];
        nzdActualRankBuffer[fromBufferIndex] = nzdActualRankBuffer[fromCachedBufferIndex];
        cadActualRankBuffer[fromBufferIndex] = cadActualRankBuffer[fromCachedBufferIndex];
        chfActualRankBuffer[fromBufferIndex] = chfActualRankBuffer[fromCachedBufferIndex];
    }

    /**
     * 指定バーへ全8通貨の順位を一括設定する。
     *
     * 一つでも無効な順位があれば全16バッファを空値にする。
     *
     * @param fromBufferIndex 設定対象バッファ番号。
     * @param fromBarM5Time 対応するM5時刻。
     * @param fromTargetM5BarTime 表示終端M5時刻。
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

        CurrencyStrengthAllRankPoint point;
        int pointIndex = provider.readPoint(fromBarM5Time, point, fromCachedPointIndex);
        fromCachedPointIndex = pointIndex;

        if (pointIndex < 0) {
            clearBufferValues(fromBufferIndex);

            return;
        }


        if (!point.isValid()) {
            clearBufferValues(fromBufferIndex);

            return;
        }

        int ranks[8];

        for (int i = 0; i < 8; i++) {
            string currencyName = context.getCurrencyName(i);
            ranks[i] = point.getLongMediumRank(currencyName);

            if (context.periodMode
                    == CURRENCY_STRENGTH_ALL_RANK_PERIOD_MEDIUM_SHORT) {
                ranks[i] = point.getMediumShortRank(currencyName);
            }

            if (ranks[i] < 1 || ranks[i] > 8) {
                clearBufferValues(fromBufferIndex);

                return;
            }
        }

        for (int i = 0; i < 8; i++) {
            setDisplayRankBufferValue(
                i,
                fromBufferIndex,
                getDisplayRankValue(ranks[i])
            );
            setActualRankBufferValue(
                i,
                fromBufferIndex,
                getActualRankValue(ranks[i])
            );
        }
    }

    /**
     * 指定バーの全16バッファを空値へ戻す。
     *
     * @param fromBufferIndex 対象バッファ番号。
     */
    void clearBufferValues(const int fromBufferIndex) {
        for (int i = 0; i < 8; i++) {
            setDisplayRankBufferValue(i, fromBufferIndex, EMPTY_VALUE);
            setActualRankBufferValue(i, fromBufferIndex, EMPTY_VALUE);
        }
    }

    /**
     * 指定通貨の表示順位バッファへ値を設定する。
     *
     * @param fromCurrencyIndex 通貨番号。
     * @param fromBufferIndex バッファ番号。
     * @param fromValue 設定値。
     */
    void setDisplayRankBufferValue(
        const int fromCurrencyIndex,
        const int fromBufferIndex,
        const double fromValue
    ) {
        switch (fromCurrencyIndex) {
            case 0:
                usdDisplayRankBuffer[fromBufferIndex] = fromValue;
                break;
            case 1:
                jpyDisplayRankBuffer[fromBufferIndex] = fromValue;
                break;
            case 2:
                eurDisplayRankBuffer[fromBufferIndex] = fromValue;
                break;
            case 3:
                gbpDisplayRankBuffer[fromBufferIndex] = fromValue;
                break;
            case 4:
                audDisplayRankBuffer[fromBufferIndex] = fromValue;
                break;
            case 5:
                nzdDisplayRankBuffer[fromBufferIndex] = fromValue;
                break;
            case 6:
                cadDisplayRankBuffer[fromBufferIndex] = fromValue;
                break;
            case 7:
                chfDisplayRankBuffer[fromBufferIndex] = fromValue;
                break;
        }
    }

    /**
     * 指定通貨の実順位バッファへ値を設定する。
     *
     * @param fromCurrencyIndex 通貨番号。
     * @param fromBufferIndex バッファ番号。
     * @param fromValue 設定値。
     */
    void setActualRankBufferValue(
        const int fromCurrencyIndex,
        const int fromBufferIndex,
        const double fromValue
    ) {
        switch (fromCurrencyIndex) {
            case 0:
                usdActualRankBuffer[fromBufferIndex] = fromValue;
                break;
            case 1:
                jpyActualRankBuffer[fromBufferIndex] = fromValue;
                break;
            case 2:
                eurActualRankBuffer[fromBufferIndex] = fromValue;
                break;
            case 3:
                gbpActualRankBuffer[fromBufferIndex] = fromValue;
                break;
            case 4:
                audActualRankBuffer[fromBufferIndex] = fromValue;
                break;
            case 5:
                nzdActualRankBuffer[fromBufferIndex] = fromValue;
                break;
            case 6:
                cadActualRankBuffer[fromBufferIndex] = fromValue;
                break;
            case 7:
                chfActualRankBuffer[fromBufferIndex] = fromValue;
                break;
        }
    }

    /**
     * DB順位を1位が上になる表示位置へ変換する。
     *
     * @param fromRank DB順位。
     * @return 1位を-1、8位を-8とした表示位置。無効時は空値。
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
     * @return 1から8の実順位。無効時は空値。
     */
    double getActualRankValue(const int fromRank) {
        if (fromRank < 1 || fromRank > 8) {
            return EMPTY_VALUE;
        }

        return (double)fromRank;
    }

    /**
     * データウィンドウ用の実順位が有効か判定する。
     *
     * @param fromValue 判定対象値。
     * @return 1から8の順位の場合true。
     */
    bool isActualRankBufferValue(const double fromValue) {
        return fromValue != EMPTY_VALUE
            && fromValue >= 1.0
            && fromValue <= 8.0;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_ALL_RANK_BUFFERS_MQH
