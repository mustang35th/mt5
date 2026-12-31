//+------------------------------------------------------------------+
//|                     CurrencyStrengthAllRankHistoryController.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_ALL_RANK_HISTORY_CONTROLLER_MQH
#define MSTNG_CURRENCY_STRENGTH_ALL_RANK_HISTORY_CONTROLLER_MQH

#include <Mstng\Indicator\CurrencyStrengthAllRankHistory\CurrencyStrengthAllRankLabels.mqh>
#include <Mstng\Indicator\CurrencyStrengthAllRankHistory\CurrencyStrengthAllRankSelection.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 全通貨順位履歴のイベントを振り分け、履歴と表示の反映順を制御する。
 */
class CurrencyStrengthAllRankHistoryController {
public:
    /**
     * 設定検査後に履歴、バッファ、クリック連携、表示の順で準備する。
     */
    int initialize(const CurrencyStrengthAllRankPeriod fromPeriod, const int fromDays,
            const int fromInterval, const int fromHeight, const bool fromHighlight,
            const CurrencyStrengthRankDatabaseProfile fromProfile, const CurrencyStrengthVoteWeightMode fromWeight,
            const string fromFileName, const bool fromSplit, const bool fromCommon) {
        context.periodMode = fromPeriod;
        context.displayDays = fromDays;
        context.intervalSeconds = fromInterval;
        context.profile = fromProfile;
        context.weightMode = fromWeight;
        context.tester = Util::isStrategyTester();
        context.logger.setLevel(LOG_INFO);
        lastDisplayStartM5BarTime = 0;
        lastCalculatedBarTime = 0;
        reloadPending = false;

        if (MQLInfoInteger(MQL_OPTIMIZATION)) {
            Print("CurrencyStrengthAllRankHistory does not support optimization");

            return INIT_FAILED;
        }

        if (context.displayDays < 1
                || context.displayDays > 366
                || context.intervalSeconds < 1
                || fromHeight < 0
                || !CurrencyStrengthCalculationProfile::isVoteWeightModeValid(
                    context.weightMode
                )) {
            return INIT_PARAMETERS_INCORRECT;
        }

        if (fromFileName == "") {
            return INIT_PARAMETERS_INCORRECT;
        }

        if (context.tester && !fromCommon) {
            Print(
                "CurrencyStrengthAllRankHistory requires Common database folder "
                + "in Strategy Tester"
            );

            return INIT_PARAMETERS_INCORRECT;
        }

        if (fromHeight > 0 && !IndicatorSetInteger(INDICATOR_HEIGHT, fromHeight)) {
            return INIT_FAILED;
        }

        if (!provider.initialize(GetPointer(context), fromFileName, fromSplit, fromCommon)
                || !buffers.initialize(GetPointer(context), GetPointer(provider), fromHighlight)
                || !selection.initialize(GetPointer(context), GetPointer(provider))
                || !labels.initialize(GetPointer(context), GetPointer(provider), GetPointer(buffers),
                    selection.sourceId())) {
            return INIT_FAILED;
        }

        context.timing.reset();

        return INIT_SUCCEEDED;
    }

    /**
     * 各インスタンスの終了処理をまとめる。
     */
    void shutdown() {
        context.timing.report(context.logger, context.getRankPeriodLabel(), true);
        selection.shutdown();
        labels.shutdown();
        provider.shutdown();
    }

    /**
     * DB履歴に変更があった範囲だけチャート時間へ割り当てる。
     */
    int calculate(const int ratesTotal, const int previousCalculated, const datetime &time[]) {
        if (ratesTotal <= 0) {
            return 0;
        }

        ArraySetAsSeries(time, true);
        datetime targetM5BarTime = context.getTargetM5BarTime(time[0]);

        if (targetM5BarTime <= 0) {
            return previousCalculated;
        }

        datetime displayStartM5BarTime = context.getDisplayStartM5BarTime(
            targetM5BarTime
        );
        bool statusChanged = false;
        bool dataChanged = false;
        datetime changedStartM5BarTime = targetM5BarTime;

        bool reload = reloadPending;
        if (reload || provider.shouldRefreshRankPoints(targetM5BarTime, context.tester)) {
            reloadPending = false;
            string previousProblem = provider.problem();
            provider.refreshRankPoints(displayStartM5BarTime, targetM5BarTime,
                changedStartM5BarTime, dataChanged, reload);
            statusChanged = previousProblem != provider.problem();
        }

        bool fullRefresh = reload || previousCalculated <= 0
            || previousCalculated > ratesTotal
            || lastDisplayStartM5BarTime <= 0
            || displayStartM5BarTime < lastDisplayStartM5BarTime;
        bool chartBarChanged = time[0] != lastCalculatedBarTime
            || ratesTotal != previousCalculated;
        bool displayRangeChanged = displayStartM5BarTime != lastDisplayStartM5BarTime;

        if (!fullRefresh && !dataChanged && !chartBarChanged && !displayRangeChanged) {
            if (statusChanged) {
                labels.updateStatus(false);
            } else {
                labels.retry();
            }

            return ratesTotal;
        }

        ulong bufferStart = GetMicrosecondCount();
        if (fullRefresh) {
            buffers.fillAllBuffers(
                ratesTotal,
                time,
                displayStartM5BarTime,
                targetM5BarTime
            );
        } else {
            int updatedBarCount = buffers.fillNewBars(
                ratesTotal,
                previousCalculated,
                time,
                displayStartM5BarTime,
                targetM5BarTime
            );

            if (dataChanged) {
                buffers.fillChangedBuffers(
                    ratesTotal,
                    time,
                    changedStartM5BarTime,
                    displayStartM5BarTime,
                    targetM5BarTime,
                    updatedBarCount
                );
            }

            buffers.clearExpiredBuffers(
                ratesTotal,
                time,
                lastDisplayStartM5BarTime,
                displayStartM5BarTime
            );
        }

        context.timing.buffers.record(bufferStart);
        lastDisplayStartM5BarTime = displayStartM5BarTime;
        lastCalculatedBarTime = time[0];
        labels.drawLatestRankLabels(ratesTotal, time, displayStartM5BarTime);

        return ratesTotal;
    }

    /**
     * タイマーは表示の再配置だけを処理する。
     */
    void onTimer() {
        labels.onTimer();
    }

    /**
     * チャート変更時に保持した最新順位から右端の通貨ラベルを再配置する。
     *
     * @param fromEventId イベントID。
     * @param fromLongParameter long型イベント値。
     * @param fromDoubleParameter double型イベント値。
     * @param fromStringParameter string型イベント値。
     */
    void onChartEvent(
        const int fromEventId,
        const long &fromLongParameter,
        const double &fromDoubleParameter,
        const string &fromStringParameter
    ) {
        if (fromEventId == CHARTEVENT_OBJECT_CLICK && labels.takeReload(fromStringParameter)) {
            reloadHistory();

            return;
        }

        if (fromEventId == CHARTEVENT_CUSTOM + CurrencyStrengthRankHistorySelection::navigationEventId()) {
            selection.handleRankHistoryNavigation(fromLongParameter, fromDoubleParameter, fromStringParameter);

            return;
        }

        if (fromEventId == CHARTEVENT_CLICK) {
            selection.sendRankHistorySelection((int)fromLongParameter, (int)fromDoubleParameter);

            return;
        }

        if (fromEventId == CHARTEVENT_CHART_CHANGE) {
            labels.onChartChange();
        }
    }

private:
    /** インスタンス固有の設定と計測。 */
    CurrencyStrengthAllRankContext context;

    /** DB取得と順位キャッシュ。 */
    CurrencyStrengthAllRankHistoryProvider provider;

    /** 描画用・実順位用のバッファ。 */
    CurrencyStrengthAllRankBuffers buffers;

    /** 最新順位と状態欄。 */
    CurrencyStrengthAllRankLabels labels;

    /** 通貨強弱パネルとの連携。 */
    CurrencyStrengthAllRankSelection selection;

    /** 前回の表示期間の開始時刻。 */
    datetime lastDisplayStartM5BarTime;

    /** 前回計算した最新チャート足の開始時刻。 */
    datetime lastCalculatedBarTime;

    /** 端末の足更新後に全期間を再取得する場合true。 */
    bool reloadPending;

    /**
     * 手動でDB接続を開き直す。チャート足の入れ替わり時は次の計算まで待つ。
     */
    void reloadHistory() {
        if (lastCalculatedBarTime <= 0) {
            return;
        }

        provider.disconnect();
        datetime targetTime = context.getTargetM5BarTime(lastCalculatedBarTime);
        datetime displayStart = context.getDisplayStartM5BarTime(targetTime);
        datetime barTimes[];
        ArraySetAsSeries(barTimes, true);
        int boundary = iBarShift(_Symbol, _Period, displayStart, false);
        int count = buffers.size();
        if (boundary >= 0) {
            count = MathMin(count, boundary + 1);
        }

        if (count <= 0 || CopyTime(_Symbol, _Period, 0, count, barTimes) != count
                || barTimes[0] != lastCalculatedBarTime) {
            reloadPending = true;
            labels.updateStatus(reloadPending);

            return;
        }

        reloadPending = false;
        datetime changedStart = displayStart;
        bool changed = false;
        if (!provider.refreshRankPoints(displayStart, targetTime, changedStart, changed, true)) {
            labels.updateStatus(reloadPending);

            return;
        }

        ulong bufferStart = GetMicrosecondCount();
        buffers.fillAllBuffers(count, barTimes, displayStart, targetTime);
        context.timing.buffers.record(bufferStart);
        lastDisplayStartM5BarTime = displayStart;
        labels.drawLatestRankLabels(count, barTimes, displayStart);
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_ALL_RANK_HISTORY_CONTROLLER_MQH
