//+------------------------------------------------------------------+
//|                                      Mtf3In3AlertAllSettings.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_MTF3_IN3_ALERT_ALL_SETTINGS_MQH
#define MSTNG_ZZE_MTF3_IN3_ALERT_ALL_SETTINGS_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Constant\SymbolNameInfoAll.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotConfig.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 全通貨収集に必要なテスター期間・銘柄・売買設定の整合性を確認する。
 */
class Mtf3In3AlertAllSettings {
public:
    enum TargetSymbolCount {
        /** Required number of FX symbols. */
        requiredTargetSymbolCount = 28
    };

    /** True in Strategy Tester. */
    bool testerMode;

    /** Explicit user confirmation of the required tester model. */
    bool oneMinuteOhlcConfirmed;

    /** Host symbol used as the common H1 clock. */
    string hostSymbolName;

    /** Configured Strategy Tester start time. */
    datetime testerStartTime;

    /** First H1 open eligible for all-symbol Alert evaluation. */
    datetime testerEvaluationStartTime;

    /** First H1 open eligible for Alert persistence. */
    datetime testerSaveStartTime;

    /** Required final H1 open for a COMPLETED Run. */
    datetime testerExpectedLastH1BarTime;

    /** Required continuous H1 evaluations before saveStart. */
    int testerMinimumWarmUpH1Bars;

    /**
     * 前回のテスター設定をクリアする。
     */
    void reset() {
        this.testerMode = false;
        this.oneMinuteOhlcConfirmed = false;
        this.hostSymbolName = "";
        this.testerStartTime = 0;
        this.testerEvaluationStartTime = 0;
        this.testerSaveStartTime = 0;
        this.testerExpectedLastH1BarTime = 0;
        this.testerMinimumWarmUpH1Bars = 0;
    }

    /**
     * テスターの収集条件を反映する。評価開始が未指定ならテスト開始時刻を使う。
     */
    void applyInputs(
        const string fromHostSymbolName,
        const datetime fromTesterStartTime,
        const datetime fromTesterEvaluationStartTime,
        const datetime fromTesterSaveStartTime,
        const datetime fromTesterExpectedLastH1BarTime,
        const int fromTesterMinimumWarmUpH1Bars,
        const bool fromOneMinuteOhlcConfirmed
    ) {
        this.testerMode = Util::isStrategyTester();
        this.oneMinuteOhlcConfirmed = fromOneMinuteOhlcConfirmed;
        this.hostSymbolName = fromHostSymbolName;
        this.testerStartTime = fromTesterStartTime;
        this.testerEvaluationStartTime =
            fromTesterEvaluationStartTime;

        if (this.testerEvaluationStartTime <= 0) {
            this.testerEvaluationStartTime = this.testerStartTime;
        }

        this.testerSaveStartTime = fromTesterSaveStartTime;
        this.testerExpectedLastH1BarTime =
            fromTesterExpectedLastH1BarTime;
        this.testerMinimumWarmUpH1Bars =
            fromTesterMinimumWarmUpH1Bars;
    }

    /**
     * Validates tester mode, H1 scope, symbols, and Alert settings.
     *
     * @param fromMarketContext Host List market context.
     * @param fromSymbolNameInfoAll Resolved target symbols.
     * @return True when all inputs are safe for collection.
     */
    bool validateInputs(
        MarketContext &fromMarketContext,
        SymbolNameInfoAll &fromSymbolNameInfoAll,
        ZigZagElliotConfig &fromConfig,
        Logger &fromLogger
    ) {
        if (!this.testerMode) {
            fromLogger.error(
                __FUNCTION__,
                "all-symbol Alert collection is available in Strategy Tester only"
            );

            return false;
        }

        if (MQLInfoInteger(MQL_OPTIMIZATION)) {
            fromLogger.error(
                __FUNCTION__,
                "all-symbol Alert collection is unavailable during optimization"
            );

            return false;
        }

        if (fromMarketContext.timeFrame != PERIOD_H1
                || fromSymbolNameInfoAll.size()
                    != requiredTargetSymbolCount
                || !this.isHostTarget(fromSymbolNameInfoAll)
                || this.testerStartTime <= 0
                || this.testerEvaluationStartTime
                    < this.testerStartTime
                || this.testerEvaluationStartTime
                    >= this.testerSaveStartTime
                || this.testerSaveStartTime <= this.testerStartTime
                || (long)(this.testerSaveStartTime
                    - this.testerEvaluationStartTime)
                    < (long)this.testerMinimumWarmUpH1Bars
                        * PeriodSeconds(PERIOD_H1)
                || this.testerExpectedLastH1BarTime
                    < this.testerSaveStartTime
                || this.testerMinimumWarmUpH1Bars < 1
                || this.testerMinimumWarmUpH1Bars > 100000
                || !this.isH1OpenTime(this.testerStartTime)
                || !this.isH1OpenTime(
                    this.testerEvaluationStartTime
                )
                || !this.isH1OpenTime(this.testerSaveStartTime)
                || !this.isH1OpenTime(
                    this.testerExpectedLastH1BarTime
                )
                || !this.oneMinuteOhlcConfirmed
                || !fromConfig.mtf3In3AlertDatabaseEnabled
                || fromConfig.mtf3In3AlertDatabaseFileName == ""
                || !fromConfig.mtf3In3AlertDatabaseUseCommonFolder
                || fromConfig.currencyStrengthEntryFilterEnabled
                || !isH1W1ConfirmationModeValid(
                    fromConfig.h1W1ConfirmationMode
                )
                || !isH1DirectionAlignmentModeValid(
                    fromConfig.h1DirectionAlignmentMode
                )
                || !isH1Ema200ConfirmationModeValid(
                    fromConfig.h1Ema200ConfirmationMode
                )) {
            fromLogger.error(
                __FUNCTION__,
                "all-symbol Alert input is invalid; tester start/evaluationStart/saveStart/expectedLast, minimum elapsed warm-up, H1 target FX, and 1 minute OHLC confirmation are required"
            );

            return false;
        }

        return true;
    }

    /**
     * Checks whether the current H1 belongs to the save period.
     *
     * @param fromH1BarTime Current H1 open.
     * @return True when Alerts may be saved.
     */
    bool isPersistenceAllowed(const datetime fromH1BarTime) {
        if (!this.testerMode || this.testerSaveStartTime <= 0) {
            return true;
        }

        return fromH1BarTime >= this.testerSaveStartTime;
    }

private:
    /**
     * Checks whether the host is one of the resolved 28 targets.
     *
     * @param fromSymbolNameInfoAll Resolved target symbols.
     * @return True when the host belongs to the target set.
     */
    bool isHostTarget(SymbolNameInfoAll &fromSymbolNameInfoAll) {
        for (int i = 0; i < fromSymbolNameInfoAll.size(); i++) {
            SymbolNameInfo *info =
                fromSymbolNameInfoAll.getSymbolNameInfo(i);

            if (info != NULL
                    && info.isTarget
                    && info.symbolName == this.hostSymbolName) {
                return true;
            }
        }

        return false;
    }

    /**
     * Checks whether a configured datetime is aligned to an H1 open.
     *
     * @param fromTime Configured server time.
     * @return True when minutes and seconds are zero.
     */
    bool isH1OpenTime(const datetime fromTime) {
        MqlDateTime dateTime;
        ZeroMemory(dateTime);

        if (!TimeToStruct(fromTime, dateTime)) {
            return false;
        }

        return dateTime.min == 0 && dateTime.sec == 0;
    }
};

#endif // MSTNG_ZZE_MTF3_IN3_ALERT_ALL_SETTINGS_MQH
